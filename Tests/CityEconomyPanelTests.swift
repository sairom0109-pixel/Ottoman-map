#if DEBUG
import Foundation
import SpriteKit
import SwiftUI
import Testing
@testable import OttomanMap

@MainActor
struct CityEconomyPanelTests {
    @Test func recruitmentCardComparisonAndCompletionNavigateToTheActualArmy() async throws {
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let world = try #require(scene.military.engine)
        let edirne = try #require(HistoricalCityAtlas.citiesByID["city-0010"])
        let filibe = try #require(HistoricalCityAtlas.citiesByID["city-0011"])
        let foreign = try #require(HistoricalCityAtlas.citiesByID["city-0003"])
        let province = try #require(world.theater.province(forCity: edirne.id))
        let controller = MilitaryController(confirmedEras: [.historical])
        scene.baselineUseMilitary(controller, era: .historical, theater: world.theater)

        func select(_ city: HistoricalCityAtlas.City) {
            let point = city.selectionPoint
            scene.baselineCamera(center: point, scale: 95 / (MapProjection.kilometersPerUnit(at: point) * MapProjection.scaleBarWidth))
            scene.update(0)
            scene.baselinePrimaryClick(point)
        }

        select(edirne)
        let camera = scene.captureSession()
        #expect(scene.baselineClickRecruitmentAction())
        #expect(controller.visible && controller.showingRecruitment && controller.constructionCityID == edirne.id)
        #expect(scene.captureSession().center == camera.center && scene.captureSession().zoom == camera.zoom)
        let initial = try #require(controller.engine)
        let redif = initial.recruitmentQuote(.redif, cityID: edirne.id)
        let gun = initial.recruitmentQuote(.siegeGun, cityID: edirne.id)
        #expect(redif.gold < gun.gold && redif.trainingDays < gun.trainingDays)
        let comparison = initial.recruitmentCities(in: province)
        #expect(comparison.contains { $0.id == edirne.id } && comparison.contains { $0.id == filibe.id })
        #expect(initial.recruitmentCities(in: nil).count > comparison.count)
        #expect(!initial.recruitmentCities(in: nil).contains { $0.id == foreign.id })

        scene.openRecruitmentCity(filibe.id)
        #expect(scene.baselineCityCard?.name == filibe.name && controller.constructionCityID == filibe.id)
        controller.recruit(.redif, displayed: redif)
        #expect(controller.engine?.state.regimentTraining == nil)
        select(edirne)
        #expect(controller.showingRecruitment && controller.constructionCityID == edirne.id)
        controller.recruit(.redif, displayed: redif)
        #expect(controller.engine?.state.regimentTraining?.first?.cityID == edirne.id)

        for _ in 0..<redif.trainingDays {
            let committed = await withCheckedContinuation { continuation in
                controller.advanceDay(while: { true }) { continuation.resume(returning: $0) }
            }
            #expect(committed)
        }
        let notices = controller.unreadNotices.filter { $0.title == "Alay eğitimi tamamlandı" }
        let notice = try #require(notices.first)
        let army = try #require(controller.noticeArmy(notice))
        #expect(notices.count == 1 && notice.body.contains(edirne.name) && notice.body.contains(RegimentKind.redif.rawValue))
        scene.focusNoticeArmy(army)
        #expect(controller.selectedArmy == army && !controller.showingRecruitment)
        #expect(controller.engine?.state.armies[army]?.regiments.contains { $0.foundingCityID == edirne.id } == true)

        select(foreign)
        #expect(!scene.baselineClickRecruitmentAction())
        #expect(scene.baselineCityCard?.name == foreign.name)
        let capital = try #require(HistoricalCityAtlas.citiesByID["city-0137"])
        var russian = world
        let capitalProvince = try #require(world.theater.province(forCity: capital.id))
        russian.switchPlayer(to: try #require(world.state.owners[capitalProvince]))
        let narrowController = MilitaryController(restored: [.historical: russian.state], confirmedEras: [.historical],
                                                  dispatches: [.historical: [notice]])
        scene.baselineUseMilitary(narrowController, era: .historical, theater: world.theater)
        scene.size = CGSize(width: 480, height: 320)
        select(capital)
        #expect(scene.baselineClickRecruitmentAction() && narrowController.constructionCityID == capital.id)
        #expect(narrowController.unreadNotices.isEmpty && narrowController.noticeArmy(notice) == nil)
        let panel = MilitaryPanel(military: narrowController, clock: StrategyClock(scenario: .historical), focus: { _ in })
        let narrow = ImageRenderer(content: panel.frame(width: 246, height: 210)).cgImage
        #expect(narrow?.width == 246 && narrow?.height == 210)
    }

    @Test func cityCardComparisonAndTreasuryKeepTheSameInvestmentTarget() throws {
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let world = try #require(scene.military.engine)
        let theater = world.theater
        let edirne = try #require(HistoricalCityAtlas.citiesByID["city-0010"])
        let filibe = try #require(HistoricalCityAtlas.citiesByID["city-0011"])
        let cetine = try #require(HistoricalCityAtlas.citiesByID["city-0003"])
        let capital = try #require(HistoricalCityAtlas.citiesByID["city-0137"])
        let rumeli = try #require(theater.province(forCity: edirne.id))
        let montenegro = try #require(theater.province(forCity: cetine.id))
        let controller = MilitaryController(confirmedEras: [.historical])
        scene.baselineUseMilitary(controller, era: .historical, theater: theater)

        func select(_ city: HistoricalCityAtlas.City) {
            let point = city.selectionPoint
            scene.baselineCamera(center: point, scale: 95 / (MapProjection.kilometersPerUnit(at: point) * MapProjection.scaleBarWidth))
            scene.update(0)
            scene.baselinePrimaryClick(point)
        }

        select(edirne)
        #expect(scene.baselineCityCard?.name == "Edirne")
        let cameraBefore = scene.captureSession()
        let highlight = scene.baselineCityHighlight
        scene.baselineSurface.baselineCounters = .init()
        #expect(scene.baselineClickInfoAction())
        #expect(controller.visible && controller.showingConstruction && controller.constructionCityID == edirne.id)
        #expect(scene.captureSession().center == cameraBefore.center && scene.captureSession().zoom == cameraBefore.zoom)
        let initial = try #require(controller.engine)
        let quote = initial.constructionEstimate(.trade, in: rumeli, cityID: edirne.id)
        controller.construct(.trade, in: rumeli, cityID: edirne.id, quotedCost: quote.cost + 10)
        #expect(controller.engine?.state.cityConstruction == nil)
        controller.construct(.trade, in: rumeli, cityID: edirne.id, quotedCost: quote.cost)
        controller.construct(.trade, in: rumeli, cityID: edirne.id, quotedCost: quote.cost)
        #expect(scene.baselineSurface.baselineCounters?.resets == 0)
        #expect(scene.baselineCityHighlight == highlight)

        select(filibe)
        #expect(controller.visible && controller.showingConstruction && controller.constructionCityID == filibe.id)
        #expect(scene.baselineCityCard?.name == "Filibe")
        controller.construct(.production, in: rumeli, cityID: edirne.id)
        let withProject = try #require(controller.engine)
        #expect(withProject.state.cityConstruction?[edirne.id]?[.production] == nil)
        #expect(withProject.state.cityConstruction?[filibe.id] == nil)
        let receipt = try #require(withProject.state.treasuryPending?.movements)
        #expect(receipt.count == 1 && receipt[0].gold == -Double(quote.cost))
        #expect(receipt[0].title.contains("Edirne") && receipt[0].title.contains("Ticaret Hanı"))
        var settled = withProject
        settled.advanceDay()
        #expect(settled.state.treasuryDay?.movements.contains(receipt[0]) == true)
        var siegeState = withProject.state
        siegeState.sieges[rumeli] = .init(attacker: "serbia", progress: 10)
        let besieged = MilitaryEngine(theater: theater, saved: siegeState)
        #expect(besieged.ongoingInvestments(in: rumeli).first?.status.contains("Duraklatıldı · Kuşatma") == true)

        controller.compareProvinceInvestments()
        #expect(controller.constructionCityID == nil)
        let projects = withProject.ongoingInvestments(for: "ottoman")
        let project = try #require(projects.first)
        #expect(project.cityID == edirne.id && project.project.remainingDays == quote.duration)
        let cities = theater.cities(in: rumeli)
        #expect(ConstructionSection.filteredCities(cities, query: "", active: nil).count == cities.count)
        #expect(ConstructionSection.filteredCities(Array(cities.reversed()), query: "", active: nil).map(\.id)
                == ConstructionSection.filteredCities(cities, query: "", active: nil).map(\.id))
        #expect(ConstructionSection.filteredCities(cities, query: " EDİRNE ", active: Set(projects.compactMap(\.cityID))).map(\.id) == [edirne.id])
        #expect(ConstructionSection.filteredCities(cities, query: "Filibe", active: [edirne.id]).isEmpty)

        scene.openInvestment(in: project.province, cityID: project.cityID)
        #expect(controller.constructionCityID == edirne.id && scene.baselineCityCard?.name == "Edirne")
        #expect(controller.engine?.state.treasuryPending?.movements == receipt)
        scene.focusInvestmentCity(filibe.id)
        let center = scene.captureSession().center
        #expect(hypot(center.x - filibe.selectionPoint.x, center.y - filibe.selectionPoint.y) < 0.0001)
        #expect(controller.constructionCityID == filibe.id)
        let receiptImage = ImageRenderer(content: TreasuryReceiptView(report: nil, investments: projects, pending: receipt,
            clock: StrategyClock(scenario: .historical), close: {})).cgImage
        #expect(receiptImage?.width == 338)

        select(cetine)
        #expect(controller.constructionCityID == cetine.id && scene.baselineCityCard?.name == cetine.name)
        controller.construct(.tax, in: montenegro, cityID: cetine.id)
        #expect(controller.message.contains("kendi kontrolündeki"))
        #expect(controller.engine?.state.cityConstruction?[cetine.id] == nil)
        #expect(controller.engine?.state.treasuryPending?.movements == receipt)

        var small = world
        let smallOwner = try #require(world.state.owners[montenegro])
        small.switchPlayer(to: smallOwner)
        var smallState = small.state
        smallState.treasuries[smallOwner]?.gold = 10
        let smallController = MilitaryController(restored: [.historical: smallState], confirmedEras: [.historical])
        scene.baselineUseMilitary(smallController, era: .historical, theater: theater)
        select(cetine)
        #expect(scene.baselineClickInfoAction() && smallController.constructionCityID == cetine.id)
        #expect(theater.cities(in: montenegro).map(\.id) == [cetine.id])
        smallController.open(province: montenegro, construction: true)
        smallController.construct(.trade, in: montenegro, cityID: cetine.id)
        #expect(smallController.message.contains("Hazine yetersiz"))
        #expect(smallController.engine?.state.treasuries[smallOwner]?.gold == 10)

        let longProvince = try #require(theater.province(forCity: capital.id))
        var russian = world
        russian.switchPlayer(to: try #require(world.state.owners[longProvince]))
        let russianController = MilitaryController(restored: [.historical: russian.state], confirmedEras: [.historical])
        scene.baselineUseMilitary(russianController, era: .historical, theater: theater)
        scene.size = CGSize(width: 480, height: 320)
        select(capital)
        #expect(scene.baselineCityCard?.name == "Sankt Petersburg")
        #expect(scene.baselineClickInfoAction())
        let panel = MilitaryPanel(military: russianController, clock: StrategyClock(scenario: .historical), focus: { _ in })
        let narrow = ImageRenderer(content: panel.frame(width: 246, height: 210)).cgImage
        #expect(narrow?.width == 246 && narrow?.height == 210)
        scene.focusInvestmentCity(capital.id)
        #expect(!russianController.visible && scene.captureSession().selectedCityID == capital.id)
    }
}
#endif
