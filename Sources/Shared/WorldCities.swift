import CoreGraphics

/// Every city with its own skyline. Landmarks are placed across the scene from 0 to 1.
extension City {
    /// Where no city is near: the same mosque among the same towers for everyone.
    static let elsewhere: [Sight] = [
        .neighbourhoodMosque(0.5), .stepped(0.33, [(12, 22), (8, 30)]), .tower(0.67, 9, 30, spire: 6), .bullet(0.25, 26, 8),
        .tower(0.76, 8, 24, slant: 4), .tower(0.385, 6, 25), .tower(0.62, 7, 21),
    ]

    static let all: [City] = middleEast + africa + asia + europe + northAmerica + southAmerica + oceania

    static func inRegion(_ r: Region) -> [City] { all.filter { $0.region == r }.sorted { $0.name < $1.name } }

    private static let middleEast: [City] = [
        City("abuDhabi", "Abu Dhabi", .middleEast, 24.45, 54.38, mosques: true, [.grandMosque(0.4), .etihad(0.64), .tower(0.76, 8, 34, spire: 8), .palms(0.2)]),
        City("amman", "Amman", .middleEast, 31.95, 35.93, [.herculesColumns(0.42), .tower(0.65, 8, 36, slant: 4), .tower(0.7, 7, 30), .mosque(0.82, hall: 24, dome: 7, minarets: [-15, 15], 30)]),
        City("baghdad", "Baghdad", .middleEast, 33.31, 44.37, dense: true, [.splitDome(0.46), .podTower(0.64, 36, pod: 9), .mosque(0.26, hall: 28, dome: 7, minarets: [-17, 17], 34, onion: true), .palms(0.77, [16, 20])]),
        City("beirut", "Beirut", .middleEast, 33.89, 35.50, mosques: true, [.mosque(0.44, hall: 38, dome: 9, minarets: [-24, -18, 18, 24], 42), .seaArch(0.68), .tower(0.27, 8, 32), .tower(0.83, 7, 26), .mountain(0.5, snow: 31, [(-230, -1), (-190, 14), (-150, 22), (-110, 20), (-70, 28), (-30, 32), (10, 29), (50, 33), (90, 26), (130, 30), (170, 20), (230, -1)])]),
        City("damascus", "Damascus", .middleEast, 33.51, 36.29, mosques: true, [.umayyad(0.5), .damascusSword(0.7), .mountain(0.84, [(-60, -1), (-30, 12), (-8, 22), (14, 18), (34, 24), (60, -1)]), .tower(0.3, 7, 20)]),
        City("doha", "Doha", .middleEast, 25.29, 51.53, dense: true, [.islamicMuseum(0.4), .hourglass(0.62), .bullet(0.55, 40, 9, spire: 7), .tower(0.69, 7, 34, slant: 5), .palms(0.24, [15, 19])]),
        City("dubai", "Dubai", .middleEast, 25.20, 55.27, dense: true, [.burjKhalifa(0.5), .burjAlArab(0.24), .museumRing(0.74), .emiratesTowers(0.625), .palms(0.35, [15, 19])]),
        City("istanbul", "Istanbul", .middleEast, 41.01, 28.98, dense: true, mosques: true, [.sultanAhmed(0.46), .hagiaSophia(0.65), .galata(0.3), .suspension(0.85, 22, tower: 30, deck: 8, side: 16), .mosque(0.15, hall: 26, dome: 7, minarets: [-17, -13, 13, 17], 34)]),
        City("jeddah", "Jeddah", .middleEast, 21.54, 39.17, dense: true, [.fountain(0.36), .mosque(0.54, hall: 26, dome: 7, minarets: [16], 36), .tower(0.69, 8, 36, slant: 4), .tower(0.75, 7, 28), .palms(0.22)]),
        City("jerusalem", "Jerusalem", .middleEast, 31.78, 35.22, mosques: true, [.domeOfTheRock(0.5), .alAqsa(0.31), .cityWall(0.7), .squareMinaret(0.88, 24, 5)]),
        City("kuwaitCity", "Kuwait City", .middleEast, 29.38, 47.99, dense: true, [.kuwaitTowers(0.42), .podTower(0.64, 44, pod: 7, tip: 58), .tower(0.72, 9, 40, slant: 6), .mosque(0.25, hall: 28, dome: 8, minarets: [-17, 17], 32)]),
        City("madinah", "Madinah", .middleEast, 24.47, 39.61, mosques: true, [.nabawi(0.5), .tower(0.1, 10, 24), .tower(0.9, 10, 22), .tower(0.04, 9, 20), .tower(0.96, 9, 25), .mountain(0.3, [(-70, -1), (-50, 10), (-34, 18), (-20, 16), (-8, 22), (6, 19), (20, 24), (36, 15), (54, 9), (70, -1)])]),
        City("makkah", "Makkah", .middleEast, 21.42, 39.83, mosques: true, [.abrajAlBait(0.6), .haram(0.3), .mountain(0.88, [(-40, -1), (-14, 12), (6, 18), (26, 10), (44, -1)]), .mountain(0.12, [(-44, -1), (-24, 12), (-6, 21), (12, 14), (40, -1)])]),
        City("manama", "Manama", .middleEast, 26.23, 50.58, dense: true, [.twinSails(0.47), .ifc(0.6, 40), .ifc(0.64, 40), .mosque(0.28, hall: 30, dome: 9, minarets: [-18, 18], 30), .palms(0.78)]),
        City("muscat", "Muscat", .middleEast, 23.59, 58.41, mosques: true, [.mosque(0.5, hall: 34, dome: 9, minarets: [-30, -22, 22], 34, onion: true), .fort(0.27), .mountain(0.82, [(-52, -1), (-30, 16), (-16, 12), (0, 26), (14, 18), (28, 23), (52, -1)])]),
        City("riyadh", "Riyadh", .middleEast, 24.71, 46.68, dense: true, [.kingdomCentre(0.44), .faisaliah(0.6), .pifTower(0.74), .majdoul(0.83), .fort(0.24)]),
        City("tehran", "Tehran", .middleEast, 35.69, 51.39, dense: true, [.azadi(0.44), .podTower(0.61, 42, pod: 10, tip: 59), .mountain(0.82, snow: 28, [(-60, -1), (-34, 16), (-12, 33), (2, 27), (20, 34), (40, 14), (60, -1)]), .tower(0.3, 8, 24)]),
    ]

    private static let africa: [City] = [
        City("alexandria", "Alexandria", .africa, 31.20, 29.92, [.fort(0.4), .tiltedDisc(0.6), .palms(0.26), .mosque(0.78, hall: 26, dome: 7, minarets: [15], 36)]),
        City("algiers", "Algiers", .africa, 36.75, 3.06, mosques: true, [.threeLeaves(0.44), .tallMinaret(0.64), .houses(0.25, [10, 12, 9, 13, 10]), .palms(0.82)]),
        City("cairo", "Cairo", .africa, 30.04, 31.24, dense: true, mosques: true, [.pyramids(0.72), .citadelMosque(0.47), .cairoTower(0.33), .squareMinaret(0.16, 28, 5)]),
        City("capeTown", "Cape Town", .africa, -33.92, 18.42, [.tableMountain(0.5), .customHouse(0.4), .tower(0.55, 9, 24), .wheel(0.66, 9), .tower(0.34, 7, 20)]),
        City("casablanca", "Casablanca", .africa, 33.57, -7.59, mosques: true, [.hassan(0.48), .tower(0.67, 8, 34, slant: 4), .tower(0.72, 8, 34, slant: -4), .palms(0.28)]),
        City("dakar", "Dakar", .africa, 14.72, -17.47, mosques: true, [.mosque(0.44, hall: 30, dome: 7, minarets: [-19, 19], 40), .lighthouse(0.68), .palms(0.26)]),
        City("johannesburg", "Johannesburg", .africa, -26.20, 28.05, dense: true, [.johannesburg(0.44), .cylinder(0.58, 11, 36), .tower(0.36, 10, 38), .podTower(0.7, 40, pod: 8)]),
        City("lagos", "Lagos", .africa, 6.50, 3.38, dense: true, [.theatre(0.38), .stays(0.64, mast: 40, reach: 36), .tower(0.26, 9, 34), .palms(0.83, [15, 19])]),
        City("marrakesh", "Marrakesh", .africa, 31.63, -8.00, mosques: true, [.squareMinaret(0.46, 37, 8), .palms(0.6, [17, 22, 18, 14]), .cityWall(0.3), .mountain(0.82, snow: 23, [(-56, -1), (-30, 14), (-14, 25), (0, 19), (16, 28), (34, 13), (56, -1)])]),
        City("nairobi", "Nairobi", .africa, -1.29, 36.82, dense: true, [.kicc(0.46), .stepped(0.59, [(11, 34), (6, 41)], spire: 6), .acacias(0.28), .tower(0.67, 8, 38), .acacias(0.8)]),
        City("tunis", "Tunis", .africa, 36.81, 10.18, mosques: true, [.squareMinaret(0.46, 30, 7), .customHouse(0.63), .houses(0.28, [9, 12, 10, 8]), .palms(0.78)]),
    ]

    private static let asia: [City] = [
        City("agra", "Agra", .asia, 27.18, 78.02, mosques: true, [.tajMahal(0.5), .palms(0.8, [13, 17]), .palms(0.2, [17, 13])]),
        City("bangkok", "Bangkok", .asia, 13.76, 100.50, dense: true, [.watArun(0.42), .chedi(0.28), .pixelTower(0.6), .tower(0.69, 8, 36, spire: 9), .stays(0.84, mast: 30, reach: 20)]),
        City("beijing", "Beijing", .asia, 39.90, 116.41, dense: true, [.templeOfHeaven(0.36), .heavenlyGate(0.54), .cctv(0.7), .twisted(0.78)]),
        City("colombo", "Colombo", .asia, 6.93, 79.86, [.lotusTower(0.46), .tower(0.6, 7, 34), .tower(0.65, 7, 34), .palms(0.3), .mosque(0.76, hall: 24, dome: 6, minarets: [-14, 14], 28, onion: true)]),
        City("delhi", "Delhi", .asia, 28.61, 77.21, dense: true, [.indiaGate(0.46), .qutub(0.34), .lotusTemple(0.62), .badshahi(0.82)]),
        City("dhaka", "Dhaka", .asia, 23.81, 90.41, dense: true, [.sangsad(0.42), .martyrs(0.6), .mosque(0.25, hall: 30, dome: 8, minarets: [-18, 18], 30), .palms(0.76)]),
        City("hoChiMinh", "Ho Chi Minh City", .asia, 10.78, 106.70, dense: true, [.bitexco(0.42), .bundled(0.58), .cathedralTwin(0.28), .palms(0.72)]),
        City("hongKong", "Hong Kong", .asia, 22.29, 114.17, dense: true, [.bankOfChina(0.44), .ifc(0.56, 50), .ifc(0.7, 54), .wheel(0.32, 10), .tower(0.38, 8, 36, spire: 8), .mountain(0.45, close: true, [(-110, -1), (-80, 16), (-50, 28), (-24, 40), (-4, 43), (14, 38), (40, 30), (70, 20), (110, -1)])]),
        City("hyderabad", "Hyderabad", .asia, 17.39, 78.49, mosques: true, [.charminar(0.47), .mosque(0.68, hall: 34, dome: 8, minarets: [-20, 20], 34, onion: true), .fort(0.27)]),
        City("islamabad", "Islamabad", .asia, 33.68, 73.05, mosques: true, [.faisalMosque(0.46), .mountain(0.78, [(-64, -1), (-40, 13), (-18, 24), (4, 18), (26, 27), (46, 12), (64, -1)]), .mountain(0.16, [(-56, -1), (-30, 17), (-10, 22), (16, 13), (44, -1)])]),
        City("jakarta", "Jakarta", .asia, -6.20, 106.82, dense: true, mosques: true, [.monas(0.43), .istiqlal(0.61), .tower(0.32, 9, 38, spire: 8), .tower(0.26, 8, 32), .palms(0.78)]),
        City("karachi", "Karachi", .asia, 24.86, 67.01, dense: true, [.quaid(0.46), .cylinder(0.61, 9, 40), .mosque(0.28, hall: 30, dome: 10, minarets: [19], 36), .tower(0.67, 8, 34), .palms(0.78)]),
        City("kolkata", "Kolkata", .asia, 22.57, 88.36, dense: true, [.victoriaMemorial(0.36), .cantilever(0.62), .palms(0.2)]),
        City("kualaLumpur", "Kuala Lumpur", .asia, 3.15, 101.71, dense: true, [.petronas(0.48), .podTower(0.62, 36, pod: 9, tip: 52), .merdeka(0.35), .mosque(0.77, hall: 26, dome: 7, minarets: [15], 34)]),
        City("lahore", "Lahore", .asia, 31.55, 74.34, dense: true, mosques: true, [.badshahi(0.42), .minarPakistan(0.62), .fort(0.76)]),
        City("mumbai", "Mumbai", .asia, 18.96, 72.82, dense: true, [.gatewayOfIndia(0.38), .tajHotel(0.53), .stays(0.75, mast: 38, reach: 28), .tower(0.28, 8, 36)]),
        City("osaka", "Osaka", .asia, 34.69, 135.50, dense: true, [.japaneseCastle(0.44), .umedaSky(0.6), .tsutenkaku(0.3), .wheel(0.74, 14)]),
        City("samarkand", "Samarkand", .asia, 39.65, 66.97, mosques: true, [.registan(0.5), .mosque(0.82, hall: 20, dome: 7.5, minarets: [-13, 13], 28, onion: true)]),
        City("seoul", "Seoul", .asia, 37.57, 126.98, dense: true, [.seoulTower(0.46), .palaceGate(0.29), .lotte(0.65), .tower(0.73, 8, 32)]),
        City("shanghai", "Shanghai", .asia, 31.23, 121.47, dense: true, [.orientalPearl(0.4), .twisted(0.6), .bottleOpener(0.53), .stepped(0.67, [(10, 28), (8, 36), (5, 41)], spire: 7), .chedi(0.24)]),
        City("singapore", "Singapore", .asia, 1.29, 103.85, dense: true, [.marinaBay(0.46), .supertrees(0.62), .wheel(0.3, 14), .tower(0.72, 8, 36), .tower(0.77, 8, 40)]),
        City("taipei", "Taipei", .asia, 25.03, 121.56, dense: true, [.taipei101(0.46), .heavenlyGate(0.64), .wheel(0.3, 11)]),
        City("tokyo", "Tokyo", .asia, 35.68, 139.76, dense: true, [.tokyoTower(0.42), .skytree(0.62), .pagoda(0.3), .tower(0.53, 10, 30), .wheel(0.74, 11), .mountain(0.87, snow: 21, [(-40, -1), (-26, 9.5), (-14, 20.2), (-5, 27), (-2, 28.4), (2, 28.4), (5, 27), (14, 20.2), (26, 9.5), (40, -1)])]),
    ]

    private static let europe: [City] = [
        City("amsterdam", "Amsterdam", .europe, 52.37, 4.90, [.houses(0.5, [15, 13, 17, 14, 16, 12, 15]), .windmill(0.3), .steeple(0.67, 40), .stoneBridge(0.82, tower: false)]),
        City("athens", "Athens", .europe, 37.98, 23.73, [.parthenon(0.47), .mountain(0.72, [(-30, -1), (-12, 16), (0, 27), (12, 15), (30, -1)]), .gateOfFive(0.28)]),
        City("barcelona", "Barcelona", .europe, 41.39, 2.17, [.sagradaFamilia(0.46), .bullet(0.6, 36, 9), .tower(0.72, 7, 32), .tower(0.76, 7, 32), .palms(0.3)]),
        City("berlin", "Berlin", .europe, 52.52, 13.40, dense: true, [.tvTower(0.5), .brandenburg(0.37), .reichstag(0.65), .victoryColumn(0.26)]),
        City("birmingham", "Birmingham", .europe, 52.48, -1.90, [.btTower(0.44), .stackedLibrary(0.56), .cylinder(0.35, 11, 26), .customs(0.71)]),
        City("brussels", "Brussels", .europe, 50.85, 4.35, [.atomium(0.42), .townHall(0.6), .triumphalArch(0.27, 28, 18)]),
        City("budapest", "Budapest", .europe, 47.50, 19.05, [.budapest(0.42), .suspension(0.7, 18, tower: 20, deck: 6, side: 14), .mosque(0.22, hall: 20, dome: 6.5, minarets: [], 0)]),
        City("cologne", "Cologne", .europe, 50.94, 6.96, [.cologne(0.42), .archBridge(0.65), .podTower(0.28, 34, pod: 8)]),
        City("copenhagen", "Copenhagen", .europe, 55.68, 12.57, [.spiralSpire(0.42), .houses(0.57, [13, 16, 12, 15, 14, 12]), .townHall(0.27, 36), .customs(0.75)]),
        City("dublin", "Dublin", .europe, 53.35, -6.26, [.needle(0.47), .harpBridge(0.6), .customs(0.33), .houses(0.76, [12, 14, 11, 13])]),
        City("edinburgh", "Edinburgh", .europe, 55.95, -3.19, [.castleRock(0.4), .gothicMonument(0.57), .townHall(0.7, 34), .mountain(0.84, close: true, [(-46, -1), (-32, 8), (-18, 14), (-8, 22), (-2, 27), (4, 24), (12, 17), (24, 15), (40, 6), (50, -1)])]),
        City("kyiv", "Kyiv", .europe, 50.45, 30.52, [.goldenDomes(0.43), .sevenSisters(0.64, 0.85), .podTower(0.77, 40, pod: 7)]),
        City("lisbon", "Lisbon", .europe, 38.72, -9.14, [.belem(0.36), .suspension(0.62, 26, tower: 34, deck: 10, side: 16), .castleRock(0.18)]),
        City("london", "London", .europe, 51.51, -0.12, dense: true, [.bigBen(0.36), .shard(0.5), .towerBridge(0.7), .wheel(0.27, 15), .gherkin(0.58), .tower(0.43, 8, 26)]),
        City("madrid", "Madrid", .europe, 40.42, -3.70, dense: true, [.gateOfFive(0.4), .leaningPair(0.54), .tower(0.66, 7, 42), .tower(0.7, 7, 46, slant: 3), .tower(0.74, 7, 44), .cathedralTwin(0.27)]),
        City("manchester", "Manchester", .europe, 53.48, -2.24, dense: true, [.overhang(0.46), .townHall(0.32), .tower(0.54, 8, 36), .tower(0.59, 8, 30), .customs(0.71)]),
        City("milan", "Milan", .europe, 45.46, 9.19, dense: true, [.duomo(0.42), .sail(0.58), .tower(0.65, 8, 40, slant: 4), .triumphalArch(0.29, 22, 18)]),
        City("moscow", "Moscow", .europe, 55.75, 37.62, dense: true, [.stBasils(0.4), .spasskaya(0.53), .sevenSisters(0.69), .twisted(0.28)]),
        City("munich", "Munich", .europe, 48.14, 11.58, [.frauenkirche(0.43), .podTower(0.6, 42, pod: 8, tip: 58), .townHall(0.28)]),
        City("paris", "Paris", .europe, 48.86, 2.35, [.eiffel(0.47), .notreDame(0.65), .triumphalArch(0.335), .sacreCoeur(0.79)]),
        City("prague", "Prague", .europe, 50.08, 14.44, [.pragueCastle(0.4), .tynChurch(0.71), .stoneBridge(0.57)]),
        City("rome", "Rome", .europe, 41.90, 12.50, [.colosseum(0.42), .stPeters(0.6), .triumphalArch(0.29, 24, 19), .obelisk(0.72, 26, 3.4)]),
        City("sarajevo", "Sarajevo", .europe, 43.86, 18.41, mosques: true, [.mosque(0.44, hall: 28, dome: 8, minarets: [17], 42), .stoneBridge(0.62, tower: false), .mountain(0.84, [(-50, -1), (-26, 18), (-6, 26), (18, 17), (50, -1)]), .mountain(0.18, [(-50, -1), (-20, 20), (4, 25), (30, 10), (46, -1)]), .tower(0.31, 8, 30)]),
        City("stockholm", "Stockholm", .europe, 59.33, 18.07, [.stockholmHall(0.42), .steeple(0.56, 42, nave: 14), .houses(0.68, [13, 15, 12, 14, 13]), .podTower(0.28, 34, pod: 7)]),
        City("venice", "Venice", .europe, 45.44, 12.32, [.campanile(0.42), .salute(0.6), .rialto(0.74), .houses(0.27, [11, 13, 10, 12])]),
        City("vienna", "Vienna", .europe, 48.21, 16.37, [.stephansdom(0.43), .wheel(0.6, 14), .karlskirche(0.29), .podTower(0.72, 40, pod: 8, tip: 54)]),
        City("warsaw", "Warsaw", .europe, 52.23, 21.01, dense: true, [.sevenSisters(0.46, 1.1), .houses(0.28, [13, 15, 12, 14, 13]), .sail(0.6, 34), .tower(0.67, 8, 38, spire: 8)]),
    ]

    private static let northAmerica: [City] = [
        City("atlanta", "Atlanta", .northAmerica, 33.75, -84.39, dense: true, [.crowned(0.46), .cylinder(0.56, 9, 38), .stepped(0.37, [(12, 30), (8, 37), (5, 41)]), .wheel(0.69, 11), .reichstag(0.24)]),
        City("boston", "Boston", .northAmerica, 42.36, -71.06, dense: true, [.customHouse(0.46), .stays(0.67, mast: 36, reach: 26), .tower(0.36, 9, 42), .tower(0.3, 11, 36, spire: 6), .oratory(0.2)]),
        City("chicago", "Chicago", .northAmerica, 41.88, -87.63, dense: true, [.willis(0.46), .hancock(0.62), .trump(0.54), .aon(0.38), .wheel(0.75, 11)]),
        City("dallas", "Dallas", .northAmerica, 32.78, -96.80, dense: true, [.reunion(0.4), .faceted(0.56), .tower(0.49, 9, 44), .stays(0.74, mast: 36, reach: 24)]),
        City("detroit", "Detroit", .northAmerica, 42.33, -83.05, dense: true, [.renCen(0.44), .suspension(0.72, 25, tower: 30, deck: 9, side: 16), .stepped(0.33, [(13, 26), (9, 33), (5, 37)], spire: 5), .gabled(0.55)]),
        City("houston", "Houston", .northAmerica, 29.76, -95.37, dense: true, [.gabled(0.46), .tower(0.38, 10, 45), .obelisk(0.68, 42, 4.6), .tower(0.55, 9, 40, slant: 3), .tower(0.3, 8, 34), .stepped(0.61, [(10, 30), (7, 38)]), .tower(0.24, 9, 30)]),
        City("lasVegas", "Las Vegas", .northAmerica, 36.17, -115.14, [.stratosphere(0.5), .glassPyramid(0.35), .wheel(0.65, 15), .palms(0.22), .tower(0.76, 12, 28), .mountain(0.5, [(-230, -1), (-190, 10), (-150, 18), (-110, 14), (-70, 22), (-40, 27), (-10, 24), (30, 30), (70, 22), (110, 18), (150, 24), (190, 12), (230, -1)])]),
        City("losAngeles", "Los Angeles", .northAmerica, 34.05, -118.24, dense: true, [.laCityHall(0.4), .usBank(0.53), .sail(0.6, 42), .observatory(0.73), .palms(0.28), .mountain(0.5, [(-220, -1), (-180, 12), (-140, 20), (-110, 16), (-70, 26), (-40, 22), (-10, 30), (20, 24), (60, 28), (100, 18), (140, 24), (180, 14), (220, -1)])]),
        City("mexicoCity", "Mexico City", .northAmerica, 19.43, -99.13, dense: true, [.victoryColumn(0.44), .stepped(0.56, [(11, 24), (8, 34), (5, 40)], spire: 11), .cathedralTwin(0.3), .tower(0.65, 8, 38, slant: 5), .mountain(0.62, snow: 18, [(-50, -1), (-36, 10), (-22, 19), (-12, 21), (0, 20), (10, 22), (22, 19), (36, 10), (50, -1)]), .mountain(0.82, snow: 22, [(-34, -1), (-20, 14), (-8, 24), (-3, 27), (3, 27), (8, 24), (20, 14), (34, -1)])]),
        City("miami", "Miami", .northAmerica, 25.76, -80.19, dense: true, [.customHouse(0.46), .palms(0.32), .tower(0.56, 8, 40), .sail(0.62, 34), .palms(0.75, [19, 15])]),
        City("minneapolis", "Minneapolis", .northAmerica, 44.98, -93.27, dense: true, [.ifc(0.46, 44), .tower(0.54, 10, 45), .stoneBridge(0.7, tower: false), .stepped(0.38, [(10, 30), (7, 38)]), .cathedralTwin(0.25)]),
        City("montreal", "Montreal", .northAmerica, 45.50, -73.57, dense: true, [.olympicTower(0.44), .oratory(0.64), .tower(0.3, 12, 34), .tower(0.55, 9, 36, slant: 5), .mountain(0.5, close: true, [(-120, -1), (-90, 10), (-60, 20), (-30, 26), (0, 28), (30, 25), (60, 18), (90, 9), (120, -1)])]),
        City("newYork", "New York", .northAmerica, 40.75, -73.99, dense: true, [.empireState(0.5), .oneWTC(0.34), .chrysler(0.61), .liberty(0.24), .suspension(0.78, 20, tower: 26, deck: 9, side: 14)]),
        City("ottawa", "Ottawa", .northAmerica, 45.42, -75.70, [.parliamentHill(0.46), .stoneBridge(0.66, tower: false), .houses(0.29, [13, 16, 12, 15])]),
        City("philadelphia", "Philadelphia", .northAmerica, 39.95, -75.17, dense: true, [.phillyHall(0.44), .crowned(0.56, 10, 38, 52), .crowned(0.62, 9, 34, 45), .suspension(0.8, 18, tower: 28, deck: 8, side: 14), .lincoln(0.25)]),
        City("sanFrancisco", "San Francisco", .northAmerica, 37.77, -122.42, dense: true, [.goldenGate(0.3), .transamerica(0.5), .salesforce(0.6), .customHouse(0.73)]),
        City("seattle", "Seattle", .northAmerica, 47.61, -122.33, dense: true, [.spaceNeedle(0.4), .tower(0.55, 11, 42), .wheel(0.68, 11), .customHouse(0.48), .mountain(0.86, close: true, snow: 27, [(-52, -1), (-26, 18), (-8, 34), (6, 34), (24, 18), (52, -1)])]),
        City("stLouis", "St. Louis", .northAmerica, 38.63, -90.20, [.gatewayArch(0.5), .capitol(0.32), .tower(0.65, 9, 28)]),
        City("toronto", "Toronto", .northAmerica, 43.65, -79.38, dense: true, [.cnTower(0.45), .oratoryDome(0.37), .tower(0.55, 10, 38), .tower(0.6, 9, 36, spire: 5), .tower(0.66, 8, 30, slant: 5)]),
        City("vancouver", "Vancouver", .northAmerica, 49.28, -123.12, dense: true, [.canadaPlace(0.38), .lookout(0.5), .suspension(0.7, 24, tower: 32, deck: 10, side: 15), .tower(0.56, 8, 34), .mountain(0.5, snow: 31, [(-200, -1), (-170, 14), (-140, 24), (-110, 20), (-80, 33), (-60, 28), (-30, 36), (0, 30), (30, 34), (60, 24), (90, 30), (120, 20), (160, 26), (200, -1)])]),
        City("washington", "Washington, D.C.", .northAmerica, 38.90, -77.04, [.obelisk(0.46), .capitol(0.63), .lincoln(0.3), .salute(0.8)]),
    ]

    private static let southAmerica: [City] = [
        City("buenosAires", "Buenos Aires", .southAmerica, -34.60, -58.38, dense: true, [.obelisk(0.44, 44, 5), .leaningMast(0.63), .oratory(0.3), .tower(0.75, 8, 32)]),
        City("rio", "Rio de Janeiro", .southAmerica, -22.91, -43.17, [.sugarloaf(0.55), .aqueduct(0.31), .palms(0.75), .tower(0.2, 8, 20), .mountain(0.24, [(-64, -1), (-46, 12), (-28, 20), (-15, 28), (-8, 32), (-2, 29), (10, 21), (30, 16), (48, 9), (64, -1)]), .mountain(0.86, [(-60, -1), (-30, 16), (-10, 22), (10, 18), (30, 24), (60, -1)])]),
        City("santiago", "Santiago", .southAmerica, -33.45, -70.67, dense: true, [.ifc(0.46, 54), .podTower(0.34, 34, pod: 7), .tower(0.55, 9, 34), .mountain(0.79, snow: 35, [(-68, -1), (-44, 23.4), (-26, 40.3), (-12, 32.5), (6, 49.4), (24, 35.1), (42, 41.6), (68, -1)])]),
        City("saoPaulo", "São Paulo", .southAmerica, -23.55, -46.63, dense: true, [.crossedStays(0.6), .stepped(0.42, [(13, 24), (9, 34), (5, 40)], spire: 8), .tower(0.34, 9, 38), .cathedralTwin(0.23)]),
    ]

    private static let oceania: [City] = [
        City("auckland", "Auckland", .oceania, -36.85, 174.76, [.podTower(0.46, 40, pod: 11, tip: 59), .archBridge(0.67), .tower(0.38, 9, 28), .tower(0.54, 8, 30, slant: 4), .mountain(0.83, [(-70, -1), (-50, 5), (-30, 10), (-12, 14), (-4, 16), (4, 16), (12, 14), (30, 10), (50, 5), (70, -1)])]),
        City("melbourne", "Melbourne", .oceania, -37.81, 144.96, dense: true, [.flinders(0.4), .artsSpire(0.54), .tower(0.63, 9, 48), .stepped(0.7, [(9, 36), (6, 43)], spire: 4), .wheel(0.27, 12)]),
        City("sydney", "Sydney", .oceania, -33.87, 151.21, dense: true, [.operaHouse(0.4), .harbourBridge(0.65), .podTower(0.27, 38, pod: 9, tip: 52)]),
    ]
}
