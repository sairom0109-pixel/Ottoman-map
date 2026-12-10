 import { readFile, writeFile } from 'node:fs/promises';
import { parseArgs } from 'node:util';

const sourceUrl = 'https://raw.githubusercontent.com/datasets/geo-countries/main/data/countries.geojson';

function roundPosition([longitude, latitude], precision = 1000) {
  return [Math.round(longitude * precision) / precision, Math.round(latitude * precision) / precision];
}

function samePosition(a, b) {
  return a[0] === b[0] && a[1] === b[1];
}

function signedArea(points) {
  const [originX, originY] = points[0];
  return points.reduce((area, [x, y], index) => {
    const [nextX, nextY] = points[(index + 1) % points.length];
    return area + (x - originX) * (nextY - originY) - (nextX - originX) * (y - originY);
  }, 0);
}

function pinnedVertex(point, shared) {
  return Math.abs(point[0]) >= 179.99 || shared.has(point.join(','));
}

function smoothShore(points, shared, tolerance) {
  // Trim small turns with a bounded displacement on every coast, including the closest LOD.
  if (points.length < 6) return points;
  const softened = points.map((point, index) => {
    if (pinnedVertex(point, shared)) return point;
    const previous = points[(index + points.length - 1) % points.length];
    const next = points[(index + 1) % points.length];
    const first = Math.hypot(point[0] - previous[0], point[1] - previous[1]);
    const second = Math.hypot(point[0] - next[0], point[1] - next[1]);
    if (Math.max(first, second) > 180 || Math.min(first, second) === 0) return point;
    const dx = (previous[0] - point[0]) / first + (next[0] - point[0]) / second;
    const dy = (previous[1] - point[1]) / first + (next[1] - point[1]) / second;
    const turn = Math.hypot(dx, dy);
    if (turn < 0.08) return point;
    const shift = Math.min(tolerance * 0.4, Math.min(first, second) * turn * 0.15);
    return [point[0] + dx / turn * shift, point[1] + dy / turn * shift];
  });
  const area = signedArea(points);
  const smoothedArea = signedArea(softened);
  return smoothedArea * area > 0 && Math.abs(smoothedArea / area - 1) < 0.12 ? softened : points;
}

function simplifyRing(ring, tolerance, precision, shared) {
  if (ring.length < 3) return null;
  const vertices = samePosition(ring[0], ring.at(-1)) ? ring.slice(0, -1) : ring;
  if (!tolerance) {
    const positions = vertices.map(position => position.slice(0, 2));
    return positions.length >= 3 && signedArea(positions) ? [...positions, positions[0]] : null;
  }

  // Split the closed ring at a distant vertex so both arcs have distinct endpoints.
  const [originX, originY] = vertices[0];
  let opposite = 1;
  let farthest = -1;
  for (let i = 1; i < vertices.length; i++) {
    const [x, y] = vertices[i];
    const distance = (x - originX) ** 2 + (y - originY) ** 2;
    if (distance > farthest) {
      farthest = distance;
      opposite = i;
    }
  }
  const closed = [...vertices, vertices[0]];
  const retained = new Uint8Array(closed.length);
  retained[0] = retained[opposite] = retained[closed.length - 1] = 1;
  const [oppositeX, oppositeY] = vertices[opposite];
  let third = 0;
  let greatestOffset = 0;
  for (let index = 1; index < vertices.length; index++) {
    const [x, y] = vertices[index];
    const offset = Math.abs((oppositeX - originX) * (y - originY) - (oppositeY - originY) * (x - originX));
    if (offset > greatestOffset) {
      greatestOffset = offset;
      third = index;
    }
  }
  retained[third] = 1;
  // Smaller or narrow rings get a lower tolerance so islands and slender peninsulas retain their shape.
  const width = greatestOffset / Math.sqrt(farthest);
  const budget = Math.min(tolerance, width * 0.09);
  const spans = [];
  let previous = 0;
  for (let index = 1; index < closed.length; index++) {
    if (!retained[index] && !pinnedVertex(closed[index], shared)) continue;
    retained[index] = 1;
    if (index - previous > 1) spans.push([previous, index]);
    previous = index;
  }
  while (spans.length) {
    const [start, end] = spans.pop();
    const [ax, ay] = closed[start];
    const [bx, by] = closed[end];
    const dx = bx - ax;
    const dy = by - ay;
    const lengthSquared = dx * dx + dy * dy;
    let extremum = -1;
    let maxError = budget * budget;
    for (let i = start + 1; i < end; i++) {
      const [x, y] = closed[i];
      const ratio = lengthSquared ? Math.min(1, Math.max(0, ((x - ax) * dx + (y - ay) * dy) / lengthSquared)) : 0;
      const error = (x - ax - ratio * dx) ** 2 + (y - ay - ratio * dy) ** 2;
      if (error > maxError) {
        extremum = i;
        maxError = error;
      }
    }
    if (extremum >= 0) {
      retained[extremum] = 1;
      spans.push([start, extremum], [extremum, end]);
    }
  }

  const chosen = [];
  for (let index = 0; index < vertices.length; index++) {
    if (retained[index]) chosen.push(vertices[index].slice(0, 2));
  }
  const points = [];
  for (const position of smoothShore(chosen, shared, budget)) {
    const point = roundPosition(position, precision);
    if (!points.length || !samePosition(point, points.at(-1))) points.push(point);
  }
  if (points.length > 1 && samePosition(points[0], points.at(-1))) points.pop();
  if (points.length >= 3 && signedArea(points)) return [...points, points[0]];
  // Skip quantization if it would collapse an island or inland hole.
  if (chosen.length >= 3 && signedArea(chosen)) return [...chosen, chosen[0]];
  return simplifyRing(ring, 0);
}

function featureName({ properties }) {
  return properties.name ?? properties.ADMIN ?? properties.admin;
}

function featureCode({ properties }) {
  return [properties['ISO3166-1-Alpha-3'], properties.ISO_A3,
    properties.iso_a3_eh, properties.iso_a3, properties.adm0_a3].find(value => value && value !== '-99');
}

function mergeCountryGeometry(base, detail) {
  const byCode = new Map(detail.features.filter(featureCode).map(feature => [featureCode(feature), feature]));
  const normalizeName = name => name.toLowerCase().replaceAll(/[^a-z0-9]/g, '');
  const byName = new Map(detail.features.map(feature => [normalizeName(featureName(feature)), feature]));
  const nameAliases = new Map([
    ['ncyprus', 'northerncyprus'],
    ['indianoceanter', 'indianoceanterritories'],
    ['ashmoreandcartieris', 'ashmoreandcartierislands'],
  ]);
  const used = new Set();
  const features = base.features.map(feature => {
    const name = normalizeName(featureName(feature));
    const match = byName.get(nameAliases.get(name) ?? name) ?? byCode.get(featureCode(feature));
    if (!match || used.has(match)) return feature;
    used.add(match);
    return { ...feature, geometry: match.geometry };
  });
  return { features: [...features, ...detail.features.filter(feature => !used.has(feature))] };
}

function sharedBorderVertices(features) {
  const owners = new Map();
  const shared = new Set();
  for (const [index, { geometry }] of features.entries()) {
    const polygons = geometry.type === 'Polygon' ? [geometry.coordinates] : geometry.coordinates;
    for (const polygon of polygons) for (const ring of polygon) for (const point of ring) {
      const key = point.join(',');
      const owner = owners.get(key);
      if (owner === undefined) owners.set(key, index);
      else if (owner !== index) shared.add(key);
    }
  }
  return shared;
}

function boundingCenter(ring) {
  let [west, south] = ring[0];
  let [east, north] = ring[0];
  for (const [longitude, latitude] of ring) {
    west = Math.min(west, longitude);
    east = Math.max(east, longitude);
    south = Math.min(south, latitude);
    north = Math.max(north, latitude);
  }
  return roundPosition([(west + east) / 2, (south + north) / 2]);
}

function countryColors(features, fixedColors = []) {
  const neighbors = features.map(() => new Set());
  const vertexOwners = new Map();
  for (const [index, { geometry }] of features.entries()) {
    const polygons = geometry.type === 'Polygon' ? [geometry.coordinates] : geometry.coordinates;
    for (const polygon of polygons) for (const ring of polygon) for (const coordinate of ring) {
      const key = roundPosition(coordinate, 100000).join(',');
      if (!vertexOwners.has(key)) vertexOwners.set(key, new Set());
      vertexOwners.get(key).add(index);
    }
  }
  for (const owners of vertexOwners.values()) {
    for (const a of owners) for (const b of owners) {
      if (a !== b) neighbors[a].add(b);
    }
  }

  const swatches = [];
  const tones = [[0.30, 0.47], [0.29, 0.56], [0.38, 0.36], [0.40, 0.47],
    [0.18, 0.54], [0.26, 0.42], [0.22, 0.62], [0.36, 0.53]];
  const hueRanges = [[8, 40], [43, 76], [78, 125], [143, 177], [185, 225], [336, 359]];
  for (let index = 0; index < 60; index++) {
    const swatch = index * 37 % 60;
    const [start, end] = hueRanges[swatch % hueRanges.length];
    const hue = (start + (end - start) * Math.floor(swatch / hueRanges.length) / 9) / 30;
    for (const [saturation, lightness] of tones) {
      const channel = offset => {
        const k = (offset + hue) % 12;
        const amplitude = saturation * Math.min(lightness, 1 - lightness);
        return Math.round(255 * (lightness - amplitude * Math.max(-1, Math.min(k - 3, 9 - k, 1))));
      };
      swatches.push([channel(0), channel(8), channel(4)]);
    }
  }
  const hex = rgb => '#' + rgb.map(value => value.toString(16).padStart(2, '0')).join('');
  const available = new Map(swatches.map(rgb => [hex(rgb), rgb]));
  const assigned = fixedColors.map(hexValue => {
    available.delete(hexValue);
    return [1, 3, 5].map(index => Number.parseInt(hexValue.slice(index, index + 2), 16));
  });
  if (available.size < features.length - fixedColors.length) throw new Error('Not enough unique country colors');
  const colors = [...fixedColors];
  const distance = (a, b) => 2 * (a[0] - b[0]) ** 2 + 4 * (a[1] - b[1]) ** 2 + 3 * (a[2] - b[2]) ** 2;
  const order = features.map((_, index) => index).slice(fixedColors.length).sort((a, b) => neighbors[b].size - neighbors[a].size);
  for (const index of order) {
    const nearby = [...neighbors[index]].map(neighbor => assigned[neighbor]).filter(Boolean);
    let bestScore = -1;
    for (const [key, rgb] of available) {
      const score = Math.min(...nearby.map(other => distance(rgb, other)));
      if (score > bestScore) {
        bestScore = score;
        assigned[index] = rgb;
        colors[index] = key;
      }
    }
    available.delete(colors[index]);
  }
  return colors;
}

function convert({ features }, tolerance, precision, colors) {
  const shared = tolerance ? sharedBorderVertices(features) : null;
  return features.map((feature, index) => {
    const { properties, geometry } = feature;
    const name = featureName(feature);
    const code = featureCode(feature);
    const { type, coordinates } = geometry;
    if (type !== 'Polygon' && type !== 'MultiPolygon') {
      throw new Error(`Unsupported geometry for ${name}: ${type}`);
    }
    const sourcePolygons = type === 'Polygon' ? [coordinates] : coordinates;
    const polygons = [];
    let mainRing;
    let largestArea = -1;
    for (const [exterior, ...holes] of sourcePolygons) {
      const area = Math.abs(signedArea(exterior));
      if (area > largestArea) {
        mainRing = exterior;
        largestArea = area;
      }
      const simplify = ring => simplifyRing(ring, tolerance, precision, shared);
      const outerRing = simplify(exterior);
      if (outerRing) polygons.push([outerRing, ...holes.map(simplify).filter(Boolean)]);
    }

    if (!colors) return { id: index + 1, name, polygons };
    return {
      id: index + 1,
      code: code && code !== '-99' ? code : null,
      name,
      color: colors[index],
      center: boundingCenter(mainRing),
      ownerId: null,
      population: properties.POP_EST ?? properties.pop_est ?? null,
      economy: properties.GDP_MD ?? properties.gdp_md ?? null,
      ...(Number.isInteger(properties.GDP_YEAR ?? properties.gdp_year)
        ? { economyYear: properties.GDP_YEAR ?? properties.gdp_year } : {}),
      troops: 0,
      ...(Number.isFinite(properties.label_x) && Number.isFinite(properties.label_y) ? {
        labelCenter: [properties.label_x, properties.label_y],
        labelName: properties.name_tr ?? name,
      } : {}),
      polygons,
    };
  });
}

async function main() {
  const { values } = parseArgs({
    options: { input: { type: 'string' }, geometry: { type: 'string' },
      output: { type: 'string' }, detail: { type: 'string' } },
  });
  const levels = { overview: [0.075, 100000], medium: [0.022, 100000], high: [0.004, 1000000], coast: [0.0012, 1000000] };
  const detail = values.detail ?? 'overview';
  if (!Object.hasOwn(levels, detail)) throw new Error('Expected overview, medium, high or coast detail');
  const [tolerance, precision] = levels[detail];
  let collection;
  if (values.input) {
    collection = JSON.parse(await readFile(values.input, 'utf8'));
  } else {
    const response = await fetch(sourceUrl, { signal: AbortSignal.timeout(30000) });
    if (!response.ok) throw new Error(`Download failed: HTTP ${response.status}`);
    collection = await response.json();
  }
  const base = collection;
  if (values.geometry) {
    collection = mergeCountryGeometry(base, JSON.parse(await readFile(values.geometry, 'utf8')));
  }
  const colors = detail === 'overview'
    ? countryColors(collection.features, values.geometry ? countryColors(base.features) : [])
    : null;
  const regions = convert(collection, tolerance, precision, colors);
  const data = Buffer.from(JSON.stringify(regions));
  const filename = detail === 'overview' ? 'map_data.json' : `map_data_${detail}.json`;
  const output = values.output ?? new URL(`./${filename}`, import.meta.url);
  await writeFile(output, data);
  console.log(`map_data: ${data.length} bytes, ${regions.length} regions`);
}

main().catch((error) => {
  console.error(error.cause?.message ?? error.message);
  process.exitCode = 1;
});
