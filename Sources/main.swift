import AppKit
import SpriteKit
import SwiftUI
import UniformTypeIdentifiers
import Combine

final class MapView: SKView {
    private var mapScene: MapScene? { scene as? MapScene }

    private var mouseTracking: NSTrackingArea?
    private var militaryVisibility: AnyCancellable?
    private var setupVisibility: AnyCancellable?
    private var momentEffects: AnyCancellable?
    private var armyBarVisibility: AnyCancellable?
    private var negotiationVisibility: AnyCancellable?
    private var chronicleVisibility: AnyCancellable?
    private var escapeMonitor: Any?

    deinit {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
    }
    private var scalePreference: AnyCancellable?
    /// Panellerin ortak ölçeği (InterfaceScale) ve ölçekle büyüyen kısıtlar.
    let interfaceMetrics = InterfaceMetrics()
    private var scaledConstraints: [(constraint: NSLayoutConstraint, base: CGFloat)] = []

    func addStrategyHUD(for scene: MapScene, clock: StrategyClock, saveGame: @escaping () -> Void,
                        exportGame: @escaping () -> Void, showMainMenu: @escaping () -> Void,
                        continueAfterCampaign: @escaping () -> Void, restartCampaign: @escaping () -> Void,
                        startCampaign: @escaping (String) -> Void = { _ in },
                        onCountryConfirmed: @escaping () -> Void) {
        let margin = StrategyHUDLayout.margin
        let military = scene.military
        let bar = host(StrategyBar(changeScenario: { [weak scene, weak clock, weak military] option in
                                    guard military?.campaign == nil else { return }
                                    scene?.changeScenario(to: option)
                                    clock?.switchTo(option, turn: (military?.day ?? 0) + 1)
                                },
                                   saveGame: saveGame, exportGame: exportGame, showMainMenu: showMainMenu,
                                   selectStartingCountry: { [weak scene] in scene?.selectStartingCountry(province: $0) },
                                   confirmStartingCountry: { [weak military, weak scene] in
                                       if military?.confirmCountry() == true {
                                           scene?.focusStartingCity()
                                           onCountryConfirmed()
                                       }
                                   },
                                   focusCampaignLocation: { [weak scene] in scene?.focusProvince($0, animated: true) },
                                   continueAfterCampaign: continueAfterCampaign, restartCampaign: restartCampaign,
                                   clock: clock, military: military,
                                   openInvestment: { [weak scene] in scene?.openInvestment(in: $0, cityID: $1) },
                                   focusNoticeCity: { [weak scene] in scene?.focusInvestmentCity($0) },
                                   focusNoticeArmy: { [weak scene] in scene?.focusNoticeArmy($0) }))
        let rail = host(StrategyRail(importBoundaries: { [weak self] in
            self?.openAdministrativeBoundaries()
        }, openMilitary: { [weak military] in
            military?.open(province: military?.selectedProvince, cityID: military?.constructionCityID)
        }, openConstruction: { [weak military] in
            military?.open(province: military?.selectedProvince, construction: true)
        }, military: military).fixedSize())
        let navigator = host(MapNavigator(
            state: scene.navigation,
            focus: { [weak scene] point in scene?.centerCamera(on: point) },
            zoomOut: { [weak scene] in scene?.zoomFromCenter(by: 1.35) },
            zoomIn: { [weak scene] in scene?.zoomFromCenter(by: 1 / 1.35) },
            focusSelection: { [weak scene] in scene?.focusSelection() },
            showWorld: { [weak scene] in scene?.showWholeWorld() }
        ).fixedSize())
        // Kapalı panel hiç kurulmaz: her ordu değişikliğinde boşuna yeniden hesaplanmasın.
        let panelGate = HUDGate(military.visible)
        let militaryPanel = host(Gated(gate: panelGate, content: MilitaryPanel(military: military, clock: clock, focus: { [weak scene] in
            scene?.centerCamera(on: $0)
        }, focusCity: { [weak scene] in
            scene?.focusInvestmentCity($0)
        }, openInvestment: { [weak scene] in
            scene?.openInvestment(in: $0, cityID: $1)
        }, openRecruitment: { [weak scene] in
            scene?.openRecruitmentCity($0)
        })))
        let startSandbox = { [weak military, weak scene] in
            if military?.confirmCountry() == true {
                scene?.focusStartingCity()
                onCountryConfirmed()
            }
        }
        // Gizli panel çizilmez ve ordu değişikliklerini izlemez (her emirde boşuna yeniden hesaplanmasın).
        let setupGate = HUDGate(military.choosingCountry && military.campaign == nil)
        let setup = host(Gated(gate: setupGate, content: NewGameSetup(military: military,
                                      openCountryList: { [weak military] in military?.showingCountryList = true },
                                      startSandbox: startSandbox, startCampaign: startCampaign)
                                        .fixedSize(horizontal: true, vertical: false)))
        setup.isHidden = !setupGate.open
        setupVisibility = military.objectWillChange.sink { [weak setup, weak military] _ in
            DispatchQueue.main.async {
                guard let military else { return }
                let open = military.choosingCountry && military.campaign == nil
                setupGate.update(open)
                setup?.isHidden = !open
            }
        }
        activateScaled([
            setup.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
            setup.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: margin),
            setup.bottomAnchor.constraint(lessThanOrEqualTo: navigator.topAnchor, constant: -6)
        ])
        militaryPanel.isHidden = true
        militaryVisibility = military.$visible.sink { [weak militaryPanel, weak scene] visible in
            panelGate.update(visible)
            militaryPanel?.isHidden = !visible
            scene?.setMilitaryPanelVisible(visible)
        }
        // Şeridin boyu tamamen kısıtlarla belirlenir; içeriği pencereyi daraltmaya/büyütmeye zorlayamaz.
        bar.sizingOptions = []
        let preferredPanelHeight = militaryPanel.heightAnchor.constraint(equalToConstant: 365)
        preferredPanelHeight.priority = .defaultHigh
        activateScaled([
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
            bar.topAnchor.constraint(equalTo: topAnchor, constant: margin),
            bar.heightAnchor.constraint(equalToConstant: StrategyHUDLayout.barHeight),
            rail.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin),
            rail.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: margin),
            rail.widthAnchor.constraint(equalToConstant: StrategyHUDLayout.railWidth),
            rail.heightAnchor.constraint(equalToConstant: StrategyHUDLayout.railHeight),
            navigator.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
            navigator.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -margin),
            navigator.widthAnchor.constraint(equalToConstant: StrategyHUDLayout.navigatorWidth),
            navigator.heightAnchor.constraint(equalToConstant: StrategyHUDLayout.navigatorHeight),
            militaryPanel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
            militaryPanel.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: margin),
            militaryPanel.widthAnchor.constraint(equalToConstant: StrategyHUDLayout.militaryWidth),
            militaryPanel.bottomAnchor.constraint(lessThanOrEqualTo: navigator.topAnchor, constant: -6),
            preferredPanelHeight
        ])
        // Seçili ordular için alt ortadaki komut şeridi; Esc seçimi bırakır.
        let armyGate = HUDGate(!military.selectedArmies.isEmpty)
        let armyBar = host(Gated(gate: armyGate, content: ArmySelectionBar(military: military)))
        armyBar.sizingOptions = [.intrinsicContentSize]
        activateScaled([
            armyBar.centerXAnchor.constraint(equalTo: centerXAnchor),
            armyBar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -margin)
        ])
        armyBar.isHidden = military.selectedArmies.isEmpty
        armyBarVisibility = military.objectWillChange.sink { [weak armyBar, weak military] _ in
            DispatchQueue.main.async {
                guard let military else { return }
                let hidden = (military.selectedArmies.isEmpty && military.selectedFleet == nil) || military.player == nil
                armyGate.update(!hidden)
                armyBar?.isHidden = hidden
            }
        }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak military, weak clock] event in
            guard let self, event.window == self.window, self.window?.attachedSheet == nil,
                  !(self.window?.firstResponder is NSText) else { return event }
            // Boşluk: zamanı başlatır / duraklatır (üst çubuktaki Oynat düğmesiyle aynı kural).
            if event.keyCode == 49, event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
                guard let clock, let military, military.player != nil, !military.choosingCountry,
                      military.negotiation == nil else { return event }
                if !event.isARepeat, clock.playing || !military.campaignBlocksTime { clock.playing.toggle() }
                return nil
            }
            guard event.keyCode == 53, military?.releaseArmies() == true else { return event }
            return nil
        }

        // Barış müzakeresi: tam pencere, açıkken haritanın üstünde durur.
        let negotiationHost = host(PeaceNegotiationView(military: military))
        negotiationHost.sizingOptions = []
        NSLayoutConstraint.activate([
            negotiationHost.leadingAnchor.constraint(equalTo: leadingAnchor),
            negotiationHost.trailingAnchor.constraint(equalTo: trailingAnchor),
            negotiationHost.topAnchor.constraint(equalTo: topAnchor),
            negotiationHost.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        negotiationHost.isHidden = military.negotiation == nil
        negotiationVisibility = military.$negotiation.sink { [weak negotiationHost] session in
            negotiationHost?.isHidden = session == nil
        }

        // Devlet meselesi, kararın sonucu ve dönem sonu: tam pencere, zaman durur.
        let chronicleHost = host(ChronicleOverlay(military: military, clock: clock, mainMenu: showMainMenu))
        chronicleHost.sizingOptions = []
        NSLayoutConstraint.activate([
            chronicleHost.leadingAnchor.constraint(equalTo: leadingAnchor),
            chronicleHost.trailingAnchor.constraint(equalTo: trailingAnchor),
            chronicleHost.topAnchor.constraint(equalTo: topAnchor),
            chronicleHost.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        chronicleHost.isHidden = military.chronicleScreen == nil
        chronicleVisibility = military.$chronicleScreen.sink { [weak chronicleHost] screen in
            chronicleHost?.isHidden = screen == nil
        }

        // Savaş, fetih ve barış gösterisi: en üstte, tıklamaları haritaya ve panellere geçirir.
        let moments = GameMomentLayerView(military: military) { [weak self] in self?.interfaceMetrics.scale ?? 1 }
        moments.translatesAutoresizingMaskIntoConstraints = false
        addSubview(moments)
        NSLayoutConstraint.activate([
            moments.leadingAnchor.constraint(equalTo: leadingAnchor),
            moments.trailingAnchor.constraint(equalTo: trailingAnchor),
            moments.topAnchor.constraint(equalTo: topAnchor),
            moments.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        if GameSounds.enabled { GameSounds.prepare() }
        momentEffects = military.$moment.compactMap { $0 }.sink { [weak self, weak scene] moment in
            scene?.playMoment(moment)
            if moment.kind == .war { self?.shakeForWar() }
        }
        scalePreference = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateInterfaceScale() }
        updateInterfaceScale(force: true)
        #if DEBUG
        // Ölçüm: seçilen HUD parçalarını kaldırır (hangisinin kasmaya yol açtığını bulmak için).
        if let remove = ProcessInfo.processInfo.environment["OTTOMAN_PERF_REMOVE"] {
            let parts: [(String, NSView)] = [("bar", bar), ("rail", rail), ("navigator", navigator), ("panel", militaryPanel),
                                             ("setup", setup), ("army", armyBar), ("negotiation", negotiationHost),
                                             ("moments", moments)]
            for (name, view) in parts where remove.split(separator: ",").contains(Substring(name)) { view.removeFromSuperview() }
        }
        #endif
    }

    private func host<Content: View>(_ content: Content) -> NSHostingView<InterfaceScaled<Content>> {
        let view = NSHostingView(rootView: InterfaceScaled(metrics: interfaceMetrics, content: content))
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        return view
    }

    private func activateScaled(_ constraints: [NSLayoutConstraint]) {
        scaledConstraints += constraints.map { ($0, $0.constant) }
        NSLayoutConstraint.activate(constraints)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateInterfaceScale()
    }

    /// Pencere boyu veya Ayarlar'daki ölçek değişince panelleri, kısıtları ve haritadaki SpriteKit
    /// göstergelerini (bilgi kartı, ölçek çubuğu, işaretler) birlikte ölçekler.
    func updateInterfaceScale(force: Bool = false) {
        let scale = InterfaceScale.value(for: bounds.size)
        mapScene?.interfaceScale = scale
        guard force || abs(scale - interfaceMetrics.scale) > 0.001 else { return }
        interfaceMetrics.scale = scale
        for item in scaledConstraints { item.constraint.constant = item.base * scale }
    }

    /// Savaş ilanında davul vuruşlarıyla eş zamanlı kısa sarsıntı (yalnız katman animasyonu; harita yeniden çizilmez).
    private func shakeForWar() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let layer else { return }
        let shake = CAKeyframeAnimation(keyPath: "transform")
        var values: [NSValue] = []
        var times: [NSNumber] = []
        let duration = 0.9
        for step in 0...36 {
            let time = Double(step) / 36 * duration
            let hit = (time >= 0.02 ? exp(-(time - 0.02) * 10) : 0) + (time >= 0.44 ? 1.3 * exp(-(time - 0.44) * 10) : 0)
            let dx = sin(time * 90) * 6 * hit
            let dy = cos(time * 77) * 4 * hit
            // Katmanın çapası sol alt köşededir: büyütmeyi pencerenin ortasına göre yap.
            let zoom = 1 + 0.012 * min(1, hit)
            let center = CGPoint(x: bounds.midX, y: bounds.midY)
            var transform = CATransform3DMakeTranslation(center.x + dx, center.y + dy, 0)
            transform = CATransform3DScale(transform, zoom, zoom, 1)
            transform = CATransform3DTranslate(transform, -center.x, -center.y, 0)
            values.append(NSValue(caTransform3D: transform))
            times.append(NSNumber(value: time / duration))
        }
        shake.values = values
        shake.keyTimes = times
        shake.duration = duration
        layer.add(shake, forKey: "warShake")
    }

    private func openAdministrativeBoundaries() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.title = "İdari sınır GeoJSON dosyası aç"
        panel.allowedContentTypes = [UTType(filenameExtension: "geojson") ?? .json, .json]
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.mapScene?.loadAdministrativeBoundaries(from: url) { [weak self] count in
                guard let window = self?.window else { return }
                let alert = NSAlert()
                alert.messageText = count > 0 ? "\(count) idari bölge yüklendi" : "İdari sınırlar açılamadı"
                alert.informativeText = count > 0
                    ? "İdari sınırlar Günümüz haritasında 200 km ölçeğinde ve daha yakında görünür."
                    : "Coğrafi koordinatlarda adlandırılmış Polygon veya MultiPolygon özellikleri içeren bir GeoJSON seç."
                alert.beginSheetModal(for: window)
            }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let mouseTracking { removeTrackingArea(mouseTracking) }
        let options: NSTrackingArea.Options = [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow,
                                               .inVisibleRect, .enabledDuringMouseDrag]
        let area = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
        addTrackingArea(area)
        mouseTracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        mapScene?.updateHover(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        if event.trackingArea == mouseTracking {
            mapScene?.clearHover()
        } else {
            super.mouseExited(with: event)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        mapScene?.scrollWheel(with: event)
    }

    override func magnify(with event: NSEvent) {
        mapScene?.magnify(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        mapScene?.rightMouseDown(with: event)
    }

    override func rightMouseDragged(with event: NSEvent) {
        mapScene?.rightMouseDragged(with: event)
    }

    override func rightMouseUp(with event: NSEvent) {
        mapScene?.rightMouseUp(with: event)
    }

    override func otherMouseDown(with event: NSEvent) {
        mapScene?.otherMouseDown(with: event)
    }

    override func otherMouseDragged(with event: NSEvent) {
        mapScene?.otherMouseDragged(with: event)
    }

    override func otherMouseUp(with event: NSEvent) {
        mapScene?.otherMouseUp(with: event)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private struct Session {
        let view: MapView
        let scene: MapScene
        let clock: StrategyClock

        var snapshot: GameSnapshot {
            GameSnapshot(map: scene.captureSession(), turn: clock.turn, speed: clock.speed, startDate: clock.startDate,
                         military: scene.military.saves, confirmedEras: scene.military.confirmedEras,
                         campaign: scene.military.campaign?.progress, continuedCampaignID: scene.military.continuation?.id,
                         dispatches: scene.military.dispatches, dayProgress: clock.dayProgress)
        }
    }

    private let saves = GameSaves()
    private var window: NSWindow?
    private var session: Session?
    private var pendingSession: Session?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        // Yürüyüş haritası büyük: oyuncu menüdeyken arka planda yüklenir, ilk emirde oyun donmaz.
        DispatchQueue.global(qos: .utility).async {
            MilitaryEngine.prepareWalkingGeometry()
            _ = SeaChart.shared
        }
        let frame = NSRect(x: 0, y: 0, width: 1100, height: 680)
        let window = NSWindow(contentRect: frame,
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.acceptsMouseMovedEvents = true
        window.minSize = NSSize(width: 640, height: 400)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.setFrameAutosaveName("OttomanMap.main")
        self.window = window
        showMainMenu()
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Menü çubuğu: Çık (⌘Q), Gizle (⌘H), Tam Ekran (⌃⌘F), Küçült (⌘M).
    private func installMainMenu() {
        let main = NSMenu()
        let app = NSMenu(title: "Ottoman Empire")
        app.addItem(withTitle: "Ottoman Empire Hakkında", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                    keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Gizle", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: "Oyundan Çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let window = NSMenu(title: "Pencere")
        let fullScreen = window.addItem(withTitle: "Tam Ekran", action: #selector(NSWindow.toggleFullScreen(_:)),
                                        keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        window.addItem(withTitle: "Küçült", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        for menu in [app, window] {
            let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
            item.submenu = menu
            main.addItem(item)
        }
        NSApp.mainMenu = main
        NSApp.windowsMenu = window
    }

    private func showMainMenu() {
        pendingSession?.view.isPaused = true
        pendingSession = nil
        if let session {
            session.clock.playing = false
            saves.remember(session.snapshot)
            session.scene.clearHover()
            session.view.isPaused = true
        }
        let menu = MainMenu(
            newGame: { [weak self] in self?.startGame() },
            startCrisis: { [weak self] id, resume in
                guard let self else { return }
                if resume, let snapshot = saves.campaignSession(id) { startGame(from: snapshot) }
                else if !resume { startGame(campaignID: id) }
            },
            resumableCampaigns: Set([CampaignDefinition.featuredID, CampaignDefinition.serbiaID].filter {
                saves.campaignSession($0) != nil
            }),
            resumeGame: { [weak self] in self?.continueGame() },
            loadGame: { [weak self] in self?.loadGame() },
            canResume: session != nil || saves.recent != nil || saves.saved != nil
        )
        display(NSHostingView(rootView: menu), title: "Ottoman Empire")
    }

    private func continueGame() {
        if let session {
            showMap(session)
        } else if let recent = saves.recent, recent.campaign != nil || recent.continuedCampaignID != nil {
            startGame(from: recent)
        } else if let saved = saves.saved {
            startGame(from: saved)
        } else {
            startGame(from: saves.recent)
        }
    }

    private func continueAfterCampaign() {
        guard let snapshot = session?.snapshot.continuingAfterCampaign() else { return }
        startGame(from: snapshot)
        if session?.snapshot.continuedCampaignID == snapshot.continuedCampaignID {
            saves.remember(snapshot)
        }
    }

    private func restartCampaign() {
        guard session?.scene.military.campaign?.progress.outcome != nil,
              let id = session?.scene.military.campaign?.definition.id else { return }
        startGame(campaignID: id)
    }

    private func startGame(from snapshot: GameSnapshot? = nil, campaignID: String? = nil) {
        guard let window else { return }
        let campaign: CampaignRun?
        let continuation: CampaignDefinition?
        do {
            campaign = try (snapshot?.campaign?.id ?? campaignID).map {
                CampaignRun(definition: try CampaignDefinition.load(id: $0), progress: snapshot?.campaign)
            }
            continuation = try snapshot?.continuedCampaignID.map { try CampaignDefinition.load(id: $0) }
            if let snapshot, let start = campaign?.definition.start {
                guard snapshot.map.scenario == start.scenario,
                      snapshot.military?[start.scenario]?.player == start.player else {
                    throw CocoaError(.fileReadCorruptFile)
                }
            }
        } catch {
            showMessage("Kampanya açılamadı", "Kampanya verisi veya kampanya kaydı okunamadı.", warning: true)
            return
        }
        let bounds = CGRect(origin: .zero, size: window.contentLayoutRect.size)
        let view = MapView(frame: bounds)
        view.ignoresSiblingOrder = true
        view.preferredFramesPerSecond = 60
        let scene = MapScene(size: bounds.size)
        let restored = snapshot?.military ?? [:]
        var confirmed = snapshot.map { saved in
            saved.confirmedEras ?? Set(restored.keys).union([saved.map.scenario])
        } ?? []
        let startingScenario = snapshot?.map.scenario ?? campaign?.definition.start.scenario ?? .historical
        if campaign != nil { confirmed.insert(startingScenario) }
        scene.military = MilitaryController(restored: restored, confirmedEras: confirmed, campaign: campaign,
                                           continuation: continuation, dispatches: snapshot?.dispatches ?? [:],
                                           aiPolicy: .economy, diplomacyEnabled: true, warAIEnabled: true, distributedAI: true,
                                           ambitionsEnabled: true)
        scene.scaleMode = .resizeFill
        if let snapshot {
            scene.restoreSession(snapshot.map)
        } else {
            scene.restoreSession(MapSessionState(scenario: startingScenario, center: .zero, zoom: 1, selection: nil))
        }
        let clock = StrategyClock(snapshot: snapshot, scenario: startingScenario,
                                  secondsPerDay: campaign?.definition.secondsPerDay ?? 2)
        scene.clock = clock
        if campaign != nil {
            clock.canAdvance = { [weak scene] in scene?.military.campaignBlocksTime == false }
        }
        clock.resolveDay = { [weak scene] canCommit, finish in
            guard let scene else { finish(false); return }
            scene.military.advanceDay(while: canCommit, completion: finish)
        }
        view.addStrategyHUD(for: scene, clock: clock,
                            saveGame: { [weak self] in self?.saveGame() },
                            exportGame: { [weak self] in self?.exportGame() },
                            showMainMenu: { [weak self] in self?.showMainMenu() },
                            continueAfterCampaign: { [weak self] in self?.continueAfterCampaign() },
                            restartCampaign: { [weak self] in self?.restartCampaign() },
                            startCampaign: { [weak self] id in self?.startGame(campaignID: id) },
                            onCountryConfirmed: { [weak self, weak scene] in
                                guard let self, let pendingSession, pendingSession.scene === scene else { return }
                                session = pendingSession
                                self.pendingSession = nil
                            })
        let newSession = Session(view: view, scene: scene, clock: clock)
        if let campaign {
            scene.prepareMap()
            guard let engine = scene.military.engine, snapshot == nil || engine.restoredFromSave,
                  campaign.isConsistent(with: engine, turn: clock.turn) else {
                showMessage("Kampanya açılamadı", "Kampanya ilerlemesi harita veya simülasyon verisiyle uyuşmuyor.",
                            warning: true)
                return
            }
        } else if continuation != nil {
            scene.prepareMap()
            guard scene.military.engine?.restoredFromSave == true else {
                showMessage("Kayıt açılamadı", "Kampanyadan devralınan devlet durumu okunamadı.", warning: true)
                return
            }
        }
        if let definition = campaign?.definition ?? continuation, let engine = scene.military.engine,
           engine.theater.era == definition.start.scenario {
            do {
                try definition.validateReferences(in: engine.theater)
            } catch {
                showMessage("Kampanya açılamadı", error.localizedDescription, warning: true)
                return
            }
        }
        if snapshot == nil && campaign == nil {
            pendingSession = newSession
        } else {
            session = newSession
        }
        view.presentScene(scene)
        if snapshot == nil, campaign != nil { scene.focusStartingCity() }
        showMap(newSession)
    }

    private func showMap(_ session: Session) {
        session.scene.setMapLabelsVisible(MenuPreferences.labelsVisible)
        let subtitle = session.scene.military.campaign?.definition.title ?? "Dünya Haritası"
        display(session.view, title: "Ottoman Empire — \(subtitle)")
        session.view.isPaused = false
    }

    private func display(_ view: NSView, title: String) {
        guard let window else { return }
        view.frame = CGRect(origin: .zero, size: window.contentLayoutRect.size)
        view.autoresizingMask = [.width, .height]
        window.contentView = view
        window.title = title
    }

    private func saveGame() {
        guard let session else { return }
        do {
            try saves.save(session.snapshot)
            let message = session.scene.military.campaign == nil
                ? "Senaryo, tur, kamera ve bölge seçimi kaydedildi."
                : "Kampanya ilerlemesi, kararlar ve harita durumu kaydedildi."
            session.scene.military.announce("Oyun kaydedildi", message)
        } catch {
            showMessage("Oyun kaydedilemedi", error.localizedDescription, warning: true)
        }
    }

    private func loadGame() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.title = "Ottoman Empire kaydını aç"
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                let data = try file.read(upToCount: GameSnapshot.maximumBytes + 1) ?? Data()
                self.startGame(from: try GameSnapshot.decode(data))
            } catch {
                self.showMessage("Kayıt açılamadı", "Geçerli bir Ottoman Empire JSON kayıt dosyası seç.",
                                 warning: true)
            }
        }
    }

    private func exportGame() {
        guard let window, let session else { return }
        let snapshot = session.snapshot
        let panel = NSSavePanel()
        panel.title = "Ottoman Empire kaydını dışa aktar"
        panel.allowedContentTypes = [.json]
        if let campaignID = snapshot.campaign?.id ?? snapshot.continuedCampaignID {
            panel.nameFieldStringValue = "OttomanMap-\(campaignID).json"
        } else {
            panel.nameFieldStringValue = snapshot.map.scenario == .historical ? "OttomanMap-1877.json" : "OttomanMap-2026.json"
        }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try snapshot.encoded().write(to: url, options: .atomic)
            } catch {
                self?.showMessage("Kayıt dışa aktarılamadı", error.localizedDescription, warning: true)
            }
        }
    }

    private func showMessage(_ title: String, _ message: String, warning: Bool = false) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = warning ? .warning : .informational
        alert.beginSheetModal(for: window)
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let session { saves.remember(session.snapshot) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
