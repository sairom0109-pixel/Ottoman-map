"""Bütün testleri paralel işlemlerde çalıştırır ve hiçbir testin atlanmadığını doğrular.

Kullanım: python3 -I tools/parallel_tests.py <test ikilisi> [iş sayısı]

- Test listesi ikilinin kendisinden alınır (--list-tests); her test tam bir kez bir işleme verilir.
- Birim = test grubu (suite). Önceki çalıştırmada uzun süren gruplar tek tek testlere bölünür.
- Uzun birimler önce başlar (önceki sürelere göre), böylece toplam süre kısalır.
- Sonunda her listelenen testin "geçti" veya "kaldı" sonucu aranır. Sonucu olmayan (çöken, takılan,
  süzgeçle eşleşmeyen) her test "ÇALIŞMADI" sayılır ve çalıştırma başarısız olur.
- Yalıtım: her birim ayrı işlemde (ortak bellek yok), kendi geçici klasörüyle (TMPDIR) çalışır.
  Önizleme/ölçüm için kullanılan OTTOMAN_* ortam değişkenleri alt işlemlere geçmez; bunlar testlerin
  dosya yazmasını ve davranışını değiştirir.
"""
import shutil
import json
import os
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

binary = os.path.abspath(sys.argv[1])
jobs = int(sys.argv[2]) if len(sys.argv) > 2 else 4
out = os.path.dirname(binary)
times_path = os.path.join(out, "test-times.json")
logs = os.path.join(out, "test-logs")
os.makedirs(logs, exist_ok=True)
for old in os.listdir(logs):
    os.remove(os.path.join(logs, old))
SPLIT_SECONDS = float(os.environ.get("TEST_SPLIT_SECONDS", "300"))
UNIT_TIMEOUT = float(os.environ.get("TEST_UNIT_TIMEOUT", "2400"))
ANSI = re.compile(r"\x1b\[[0-9;]*m")
RESULT = re.compile(r"^[✔✘] Test (\S+\)) (passed|failed)", re.M)
leaked = sorted(key for key in os.environ if key.startswith("OTTOMAN_"))
child_env = {key: value for key, value in os.environ.items() if not key.startswith("OTTOMAN_")}
if leaked:
    print("Uyarı: şu ortam değişkenleri testlere geçirilmedi: " + ", ".join(leaked), flush=True)
scratch = os.path.join(out, "test-tmp")
shutil.rmtree(scratch, ignore_errors=True)

listing = subprocess.run([binary, "--list-tests"], capture_output=True, text=True, check=True).stdout
tests = [line.strip() for line in listing.splitlines() if "/" in line and line.strip().endswith(")")]
if not tests:
    sys.exit("Test listesi boş geldi; çalıştırma durduruldu.")
if len(set(tests)) != len(tests):
    sys.exit("Test listesinde aynı kimlik iki kez var; çalıştırma durduruldu.")
try:
    previous = json.load(open(times_path))
except (OSError, ValueError):
    previous = {}

suites = {}
for test in tests:
    suites.setdefault(test.rsplit("/", 1)[0], []).append(test)
units = []  # (ad, süzgeç, beklenen testler)
for suite, members in suites.items():
    if len(members) > 1 and previous.get(suite, 0) > SPLIT_SECONDS:
        # Kimliğin sonunda kaynak konumu da bulunur; "$" kullanılmaz, ad "()" ile bittiği için tek testle eşleşir.
        units += [(test, "^" + re.escape(test), [test]) for test in members]
    else:
        units.append((suite, "^" + re.escape(suite + "/"), members))
# Her test tam olarak bir birimde olmalı: ne eksik ne iki kez.
assigned = [test for unit in units for test in unit[2]]
if sorted(assigned) != sorted(tests):
    sys.exit("Birimlere dağıtım test listesiyle örtüşmüyor; çalıştırma durduruldu.")
# Uzun süren önce; hiç ölçülmemiş birimler en başta (bilinmeyen süre tehlikelidir).
units.sort(key=lambda unit: -previous.get(unit[0], 10_000))


def run(unit):
    name, pattern, expected = unit
    started = time.time()
    safe = re.sub(r"[^A-Za-z0-9_.-]", "_", name)[:120]
    log = os.path.join(logs, safe + ".log")
    temp = os.path.join(scratch, safe)
    os.makedirs(temp, exist_ok=True)
    env = dict(child_env, TMPDIR=temp + "/")
    try:
        result = subprocess.run([binary, "--filter", pattern], capture_output=True, text=True,
                                timeout=UNIT_TIMEOUT, env=env)
        output, code = result.stdout + result.stderr, result.returncode
    except subprocess.TimeoutExpired as error:
        output = (error.stdout or b"").decode(errors="replace") if isinstance(error.stdout, bytes) else (error.stdout or "")
        output += f"\nZAMAN AŞIMI: {UNIT_TIMEOUT:.0f} sn"
        code = -1
    output = ANSI.sub("", output)
    open(log, "w").write(output)
    elapsed = time.time() - started
    print(f"  {'✔' if code == 0 else '✘'} {name} · {elapsed:.0f} sn", flush=True)
    return name, expected, output, code, elapsed, log


wall = time.time()
print(f"{len(tests)} test, {len(units)} birim, {jobs} paralel işlem", flush=True)
with ThreadPoolExecutor(max_workers=jobs) as pool:
    results = list(pool.map(run, units))

timings = dict(previous)
passed, failed, missing, crashed = [], [], [], []
def complete(output, expected):
    count = re.search(r"Test run with (\d+) tests?", output)
    return count is not None and int(count.group(1)) == len(expected)


for name, expected, output, code, elapsed, log in results:
    # Yalnız eksiksiz çalışmış birimlerin süresi kaydedilir; yarım kalan çalıştırma bölme kararını bozmasın.
    if complete(output, expected):
        timings[name] = round(elapsed, 1)
        if name not in suites:
            # Bölünmüş grubun toplam süresi bir sonraki bölme kararı için saklanır.
            suite = name.rsplit("/", 1)[0]
            parts = [r for r in results if r[0].startswith(suite + "/")]
            if all(complete(r[2], r[1]) for r in parts):
                timings[suite] = round(sum(r[4] for r in parts), 1)
    reported = {}
    for function, verdict in RESULT.findall(output):
        reported.setdefault(function, []).append(verdict)
    names = {test.rsplit("/", 1)[1]: test for test in expected}
    for function, test in names.items():
        verdicts = reported.get(function, [])
        if len(verdicts) > 1:
            crashed.append((name, f"{test} {len(verdicts)} kez sonuç verdi", log))
        if "failed" in verdicts:
            failed.append((test, log))
        elif verdicts == ["passed"]:
            passed.append(test)
        elif not verdicts:
            missing.append((test, log))
    # Süzgeç beklenmeyen bir testi de çalıştırdıysa (başka grubun testi) bu da sorundur.
    extra = sorted(set(reported) - set(names))
    if extra:
        crashed.append((name, "beklenmeyen testler çalıştı: " + ", ".join(extra), log))
    count = re.search(r"Test run with (\d+) tests?", output)
    if not count:
        crashed.append((name, f"çıkış kodu {code}, özet satırı yok (çökme veya zaman aşımı)", log))
    elif int(count.group(1)) != len(expected):
        crashed.append((name, f"{count.group(1)} test çalıştı, {len(expected)} bekleniyordu", log))
    elif code != 0 and not any(test in names.values() for test, _ in failed):
        crashed.append((name, f"testler geçti ama işlem {code} koduyla bitti", log))
json.dump(timings, open(times_path, "w"), indent=1, sort_keys=True)
shutil.rmtree(scratch, ignore_errors=True)

combined = os.path.join(out, "test-all.log")
with open(combined, "w") as handle:
    for name, _, output, _, _, _ in sorted(results):
        handle.write(f"===== {name}\n{output}\n")

print()
print(f"Sonuç: {len(passed)} geçti, {len(failed)} kaldı, {len(missing)} çalışmadı · "
      f"{len(tests)} testin hepsi denetlendi · {time.time() - wall:.0f} sn")
for test, log in failed:
    print(f"✘ KALDI: {test}")
    for line in open(log):
        if "recorded an issue" in line and test.rsplit("/", 1)[1].split("(")[0] in line:
            print("    " + line.strip()[:400])
for test, log in missing:
    print(f"✘ ÇALIŞMADI (sonuç yok): {test} · günlük: {log}")
for name, code, log in crashed:
    print(f"✘ İŞLEM SORUNU: {name} · {code} · günlük: {log}")
print(f"Tüm çıktı: {combined}")
sys.exit(0 if not failed and not missing and not crashed and len(passed) == len(tests) else 1)
