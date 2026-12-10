import AppKit
import SpriteKit
import SwiftUI
import UniformTypeIdentifiers
import Combine

final class MapView: SKView {
    private var mapScene: MapScene? { scene as? MapScene }

    private var mouseTracking: NSTrackingArea?
    private var militaryVisibility: AnyCancellable?

    func addStrategyHUD(for scene: MapScene, clock: StrategyClock, saveGame: @escaping () -> Void,
                        exportGame: @escaping () -> Void, showMainMenu: @escaping () -> Void,
                        continueAfterCampaign: @escaping () -> Void, restartCampaign: @escaping () -> Void,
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
        }).fixedSize())
        let navigator = host(MapNavigator(
            state: scene.navigation,
            focus: { [weak scene] point in scene?.centerCamera(on: point) },
            zoomOut: { [weak scene] in scene?.zoomFromCenter(by: 1.35) },
            zoomIn: { [weak scene] in scene?.zoomFromCenter(by: 1 / 1.35) },
            focusSelection: { [weak scene] in scene?.focusSelection() },
            showWorld: { [weak scene] in scene?.showWholeWorld() }
        ).fixedSize())
        let militaryPanel = host(MilitaryPanel(military: military, clock: clock, focus: { [weak scene] in
            scene?.centerCamera(on: $0)
        }, focusCity: { [weak scene] in
            scene?.focusInvestmentCity($0)
        }, openInvestment: { [weak scene] in
            scene?.openInvestment(in: $0, cityID: $1)
        }, openRecruitment: { [weak scene] in
            scene?.openRecruitmentCity($0)
        }))
        militaryPanel.isHidden = true
        militaryVisibility = military.$visible.sink { [weak militaryPanel, weak scene] visible in
            militaryPanel?.isHidden = !visible
            scene?.setMilitaryPanelVisible(visible)
        }
        let preferredPanelHeight = militaryPanel.heightAnchor.constraint(equalToConstant: 365)
        preferredPanelHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([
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
    }

    private func host<Content: View>(_ content: Content) -> NSHostingView<Content> {
        let view = NSHostingView(rootView: content)
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        return view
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
        let frame = NSRect(x: 0, y: 0, width: 1100, height: 680)
        let window = NSWindow(contentRect: frame,
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.acceptsMouseMovedEvents = true
        window.minSize = NSSize(width: 480, height: 320)
        self.window = window
        showMainMenu()
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
                                           aiPolicy: .economy, diplomacyEnabled: true, warAIEnabled: true, distributedAI: true)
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
