import Foundation
import Testing
@testable import Railbar

@Suite("SNCF Portal Decoding & Progress")
struct RailbarTests {

    @Test("Decodes numeric TGV GPS payload and converts m/s to km/h")
    func decodeNumericGPS() throws {
        let json = """
        {
          "success": true,
          "fix": 8,
          "timestamp": 1650957980,
          "latitude": 49.070141667,
          "longitude": 1.51737,
          "altitude": 18.69,
          "speed": 83.333,
          "heading": 329.3
        }
        """.data(using: .utf8)!

        let gps = try JSONDecoder().decode(TrainGPSResponse.self, from: json)
        #expect(gps.speedKmh == 300)
        #expect(gps.altitudeValue == 18.69)
    }

    @Test("Decodes live Intercites string GPS and realtimeDate details")
    func decodeLiveIntercitesPayload() throws {
        let gpsJSON = """
        {"latitude":"44.767349","longitude":"-0.546729","speed":"21.793","altitude":"11.369","timestamp":"1798039458","success":true}
        """.data(using: .utf8)!

        let detailsJSON = """
        {
          "number": "4665",
          "stops": [
            {
              "code": "FRBOJ",
              "label": "Bordeaux Saint-Jean",
              "departure": {
                "date": "2026-12-23T16:11:00+01:00",
                "realtimeDate": "2026-12-23T16:11:00+01:00"
              },
              "progress": {
                "progressPercentage": 5.048,
                "traveledDistance": 5944.47,
                "remainingDistance": 111809.78
              }
            },
            {
              "code": "FRAGF",
              "label": "Agen",
              "arrival": {
                "date": "2026-12-23T17:23:00+01:00",
                "realtimeDate": "2026-12-23T17:28:00+01:00"
              },
              "progress": {
                "progressPercentage": 0,
                "traveledDistance": 0,
                "remainingDistance": 61288.11
              }
            }
          ]
        }
        """.data(using: .utf8)!

        let connJSON = """
        {"grant":true,"class":"2","ip":"10.0.0.2"}
        """.data(using: .utf8)!

        let gps = try JSONDecoder().decode(TrainGPSResponse.self, from: gpsJSON)
        let details = try JSONDecoder().decode(TrainDetailsResponse.self, from: detailsJSON)
        let conn = try JSONDecoder().decode(ConnectionStatusResponse.self, from: connJSON)

        let iso = ISO8601DateFormatter()
        let now = iso.date(from: "2026-12-23T16:23:00+01:00")!
        let snapshot = TrainSnapshot.build(
            gps: gps,
            details: details,
            connection: conn,
            portalKind: .intercites,
            now: now
        )

        #expect(snapshot.trainLabel == "Intercités 4665")
        #expect(snapshot.speedKmh == 78)
        #expect(snapshot.nextStop?.label == "Agen")
        #expect(snapshot.delayMinutes == 5)
        #expect(snapshot.remainingDistanceKm == 173)
        #expect(snapshot.progressPercent == 3)
        #expect(snapshot.wifiActive == true)
    }

    @Test("Decodes nested stopList.stops variant")
    func decodeNestedStopList() throws {
        let json = """
        {
          "trainNumber": "8542",
          "stopList": {
            "stops": [
              {
                "code": "FRBOJ",
                "name": "Bordeaux St-Jean",
                "departure": {
                  "date": "2026-06-06T08:40:00+02:00",
                  "realDate": "2026-06-06T08:40:00+02:00"
                }
              }
            ]
          }
        }
        """.data(using: .utf8)!

        let details = try JSONDecoder().decode(TrainDetailsResponse.self, from: json)
        #expect(details.number == "8542")
        #expect(details.stops.count == 1)
        #expect(details.stops[0].label == "Bordeaux St-Jean")
    }

    @Test("Computes personal leg metrics separately from global terminus")
    func personalVsGlobalMetrics() {
        let iso = ISO8601DateFormatter()
        let stops = [
            TrainStop(
                code: "FRBOJ",
                label: "Bordeaux Saint-Jean",
                theoricDate: iso.date(from: "2026-12-23T16:00:00+01:00"),
                realDate: iso.date(from: "2026-12-23T16:00:00+01:00"),
                progress: StopProgress(progressPercentage: 50, traveledDistance: 60_000, remainingDistance: 60_000)
            ),
            TrainStop(
                code: "FRAGF",
                label: "Agen",
                theoricDate: iso.date(from: "2026-12-23T17:00:00+01:00"),
                realDate: iso.date(from: "2026-12-23T17:00:00+01:00"),
                progress: StopProgress(progressPercentage: 0, traveledDistance: 0, remainingDistance: 120_000)
            ),
            TrainStop(
                code: "FRXMW",
                label: "Toulouse Matabiau",
                theoricDate: iso.date(from: "2026-12-23T18:00:00+01:00"),
                realDate: iso.date(from: "2026-12-23T18:00:00+01:00")
            )
        ]

        let details = TrainDetailsResponse(number: "4665", carrier: nil, stops: stops)
        let now = iso.date(from: "2026-12-23T16:30:00+01:00")!
        let snapshot = TrainSnapshot.build(gps: nil, details: details, connection: nil, portalKind: .intercites, now: now)

        let global = snapshot.globalMetrics
        #expect(global.destinationLabel == "Toulouse Matabiau")
        #expect(global.progressPercent == 25)
        #expect(global.remainingDistanceKm == 180)

        let personal = snapshot.personalMetrics(originCode: "FRBOJ", destinationCode: "FRAGF")
        #expect(personal?.destinationLabel == "Agen")
        #expect(personal?.progressPercent == 50)
        #expect(personal?.remainingDistanceKm == 60)
        #expect(personal?.remainingTime == 1800)
    }

    @Test("Parses SNCF Calendar event notes for coach, seat, class and stops")
    func parseCalendarEvent() {
        let title = "Intercités 4665 : Bordeaux Saint-Jean → Toulouse Matabiau"
        let notes = """
        2e classe - Voiture 4, Place 52
        """
        #expect(CalendarTicketParser.matchesTrain(
            title: title,
            notes: notes,
            location: nil,
            trainNumber: "4665",
            stopLabels: ["Bordeaux Saint-Jean", "Agen", "Toulouse Matabiau"]
        ))

        let stops = [
            TrainStop(code: "FRBOJ", label: "Bordeaux Saint-Jean", theoricDate: nil, realDate: nil),
            TrainStop(code: "FRAGF", label: "Agen", theoricDate: nil, realDate: nil),
            TrainStop(code: "FRXYT", label: "Toulouse Matabiau", theoricDate: nil, realDate: nil),
            TrainStop(code: "FRMSC", label: "Marseille Saint-Charles", theoricDate: nil, realDate: nil)
        ]

        let seat = CalendarTicketParser.parse(title: title, notes: notes, location: nil, stops: stops)
        #expect(seat?.coachNumber == 4)
        #expect(seat?.seatNumber == "52")
        #expect(seat?.travelClass == "2")
        #expect(seat?.originCode == "FRBOJ")
        #expect(seat?.destinationCode == "FRXYT")
    }

    @Test("Decodes GTFS-RT protobuf TripUpdate delay for SNCF train number")
    func decodeGTFSRealtimeProtobuf() {
        // Hand-encoded minimal FeedMessage -> entity(2) -> trip_update(3) ->
        //   trip(1) { trip_id(1) = "OCESN4665F1187_F:IC" }
        //   stop_time_update(2) { arrival(2) { delay(1) = 300 } }
        func varint(_ v: Int) -> [UInt8] {
            var n = UInt64(bitPattern: Int64(v))
            var out: [UInt8] = []
            while n >= 0x80 {
                out.append(UInt8((n & 0x7F) | 0x80))
                n >>= 7
            }
            out.append(UInt8(n))
            return out
        }
        func lenDelim(_ field: Int, _ payload: [UInt8]) -> [UInt8] {
            varint((field << 3) | 2) + varint(payload.count) + payload
        }

        let tripIdBytes = Array("OCESN4665F1187_F:IC".utf8)
        let tripDesc = lenDelim(1, tripIdBytes)
        let zeroArrival = varint((1 << 3) | 0) + varint(0)
        let delayArrival = varint((1 << 3) | 0) + varint(300) // delay = 300s (5 min)

        // Entity 1: same train ID with 0s delay; Entity 2: +300s at next stop followed by 0s recovery at terminus
        let entity1 = lenDelim(3, lenDelim(1, tripDesc) + lenDelim(2, lenDelim(2, zeroArrival)))
        let entity2 = lenDelim(
            3,
            lenDelim(1, tripDesc)
                + lenDelim(2, lenDelim(2, delayArrival))
                + lenDelim(2, lenDelim(2, zeroArrival))
        )
        let feedMessage = lenDelim(2, entity1) + lenDelim(2, entity2)

        let delay = GTFSRealtimeParser.delaySeconds(forTrainNumber: "4665", in: Data(feedMessage))
        #expect(delay == 300)
        #expect(GTFSRealtimeParser.delaySeconds(forTrainNumber: "9999", in: Data(feedMessage)) == nil)
    }

    @Test("Builds offline snapshot from standalone Apple Calendar event and live delay")
    func buildOfflineCalendarSnapshot() {
        let iso = ISO8601DateFormatter()
        let dep = iso.date(from: "2026-12-23T16:11:00+01:00")!
        let arr = iso.date(from: "2026-12-23T18:37:00+01:00")!
        let now = iso.date(from: "2026-12-23T17:24:00+01:00")!

        let train = CalendarTicketParser.parseStandaloneTrain(
            title: "Intercités 4665 : Bordeaux Saint-Jean → Toulouse Matabiau",
            notes: "2e classe · Voiture 4, Place 52",
            location: nil,
            startDate: dep,
            endDate: arr
        )
        #expect(train?.trainNumber == "4665")
        #expect(train?.portalKind == .intercites)
        #expect(train?.originLabel == "Bordeaux Saint-Jean")
        #expect(train?.destinationLabel == "Toulouse Matabiau")

        let snapshot = TrainSnapshot.fromCalendar(train!, realtimeDelayMinutes: 5, now: now)
        #expect(snapshot.isLiveTelemetry == false)
        #expect(snapshot.delayMinutes == 5)
        #expect(snapshot.origin?.label == "Bordeaux Saint-Jean")
        #expect(snapshot.destination?.label == "Toulouse Matabiau")
        #expect(snapshot.progressPercent == 48)
    }

    @Test("Merges fresher GTFS-RT delay onto upcoming stops of onboard snapshot")
    func mergeRealtimeDelayIntoOnboardSnapshot() {
        let iso = ISO8601DateFormatter()
        let stops = [
            TrainStop(
                code: "FRBOJ",
                label: "Bordeaux Saint-Jean",
                theoricDate: iso.date(from: "2026-12-23T16:11:00+01:00"),
                realDate: iso.date(from: "2026-12-23T16:11:00+01:00")
            ),
            TrainStop(
                code: "FRXYT",
                label: "Toulouse Matabiau",
                theoricDate: iso.date(from: "2026-12-23T18:37:00+01:00"),
                realDate: iso.date(from: "2026-12-23T18:37:00+01:00")
            )
        ]
        let details = TrainDetailsResponse(number: "4665", carrier: nil, stops: stops)
        let now = iso.date(from: "2026-12-23T17:15:00+01:00")!
        let onboard = TrainSnapshot.build(gps: nil, details: details, connection: nil, portalKind: .intercites, now: now)
        #expect(onboard.delayMinutes == 0)

        let merged = onboard.applyingRealtimeDelay(5)
        #expect(merged.delayMinutes == 5)
        #expect(merged.stops[0].delayMinutes == 0) // already departed
        #expect(merged.stops[1].delayMinutes == 5)
        #expect(merged.stops[1].realDate == iso.date(from: "2026-12-23T18:42:00+01:00"))
    }

    @Test("Parses dossier fallback response from onboard portal")
    func parseDossierFallbackResponse() {
        let json = """
        {
          "grantId": "grant-sample",
          "travel": {
            "data": {
              "origin": { "code": "FRBOJ", "name": "BORDEAUX-SAINT-JEAN" },
              "destination": { "code": "FRXYT", "name": "TOULOUSE MATABIAU" },
              "travelClass": "2"
            }
          }
        }
        """.data(using: .utf8)!

        let info = TravelTicketInfo.parse(from: json, reference: "abc123")
        #expect(info?.reference == "ABC123")
        #expect(info?.originCode == "FRBOJ")
        #expect(info?.destinationCode == "FRXYT")
        #expect(info?.travelClass == "2")
    }

    @Test("Parses GeoJSON train/graph LineString coordinates")
    func parseTrainGraphGeoJSON() {
        let json = """
        {
          "type": "Feature",
          "geometry": {
            "type": "LineString",
            "coordinates": [[-0.556, 44.825], [0.620, 44.207], [1.453, 43.611]]
          }
        }
        """.data(using: .utf8)!

        let points = TrainGraphParser.parse(from: json)
        #expect(points.count == 3)
        #expect(points[0].latitude == 44.825)
        #expect(points[0].longitude == -0.556)
        #expect(points[2].latitude == 43.611)
    }

    @Test("Parses Wi-Fi coverage levels and detects upcoming weak zone")
    func parseCoverageSummary() {
        let json = """
        [
          {"quality": 5},
          {"quality": 4},
          {"quality": 3},
          {"quality": 1},
          {"quality": 5}
        ]
        """.data(using: .utf8)!

        let cov = CoverageSummary.parse(from: json)
        #expect(cov?.upcomingLevels == [5, 4, 3, 1, 5])
        #expect(cov?.nextWeakZoneMinutes == 6)
    }

    @Test("Parses station trainboard departures and tracks trip stats")
    func parseTrainboardAndTripStats() {
        let json = """
        {
          "departures": [
            {
              "carrier": "TER",
              "number": "87102",
              "destination": "Albi-Ville",
              "departureTime": "18:52",
              "delay": 5,
              "platform": "B"
            }
          ]
        }
        """.data(using: .utf8)!

        let deps = StationDeparture.parse(from: json)
        #expect(deps.count == 1)
        #expect(deps[0].trainLabel == "TER 87102")
        #expect(deps[0].destination == "Albi-Ville")
        #expect(deps[0].delayMinutes == 5)
        #expect(deps[0].platform == "B")

        var stats = TripStats()
        let s1 = TrainSnapshot(
            portalKind: .tgv, trainLabel: "TGV 6115", speedKmh: 280, altitudeMeters: 180,
            latitude: nil, longitude: nil, heading: nil, stops: [], nextStopIndex: nil,
            progressFraction: 0.4, remainingDistanceKm: 200, delayMinutes: 0,
            wifiActive: true, wifiQuality: 5, connectedDevices: 42, connectionClass: nil,
            isLiveTelemetry: true, updatedAt: Date()
        )
        let s2 = TrainSnapshot(
            portalKind: .tgv, trainLabel: "TGV 6115", speedKmh: 300, altitudeMeters: 210,
            latitude: nil, longitude: nil, heading: nil, stops: [], nextStopIndex: nil,
            progressFraction: 0.5, remainingDistanceKm: 180, delayMinutes: 0,
            wifiActive: true, wifiQuality: 4, connectedDevices: 45, connectionClass: nil,
            isLiveTelemetry: true, updatedAt: Date()
        )
        stats.record(snapshot: s1)
        stats.record(snapshot: s2)
        #expect(stats.maxSpeedKmh == 300)
        #expect(stats.averageSpeedKmh == 290)
        #expect(stats.altitudeMeters == 210)
        #expect(stats.connectedDevices == 45)
    }

    @Test("Parses bar attendance, food trolley, destination weather, and nearby POI")
    func parseOnboardServices() {
        let barJSON = #"{"open": true, "attendance": 2, "waitingTime": 6, "coach": 4}"#.data(using: .utf8)!
        let bar = BarAttendanceInfo.parse(from: barJSON)
        #expect(bar?.level == .moderate)
        #expect(bar?.waitingMinutes == 6)
        #expect(bar?.coachNumber == 4)

        let trolleyJSON = #"{"next":"9","current":"8","updatedAt":"2026-12-25T09:10:03+01:00"}"#.data(using: .utf8)!
        let trolley = FoodTrolleyInfo.parse(from: trolleyJSON)
        #expect(trolley?.coachNumber == 8)
        #expect(trolley?.nextCoachNumber == 9)

        let weatherJSON = #"{"stationName":"Toulouse Matabiau","current":{"temperature":{"current":5.02,"min":5.02,"max":5.02},"weatherId":741,"weatherIcon":"50d"}}"#.data(using: .utf8)!
        let weather = DestinationWeather.parse(from: weatherJSON)
        #expect(weather?.temperatureC == 5)
        #expect(weather?.symbolName == "cloud.fog.fill")

        let flatWeatherJSON = #"{"temperature": 14.4, "condition": "partly_cloudy"}"#.data(using: .utf8)!
        let flatWeather = DestinationWeather.parse(from: flatWeatherJSON)
        #expect(flatWeather?.temperatureC == 14)
        #expect(flatWeather?.symbolName == "cloud.sun.fill")

        let poiJSON = #"{"pois": [{"name": "Viaduc de Garabit", "category": "heritage"}]}"#.data(using: .utf8)!
        let poi = NearbyPOI.parse(from: poiJSON)
        #expect(poi?.name == "Viaduc de Garabit")
    }

    @Test("Detects newer GitHub Release version and DMG asset")
    func detectNewerReleaseUpdate() {
        let json = """
        {
          "tag_name": "v1.2.0",
          "html_url": "https://github.com/mosdevstudio/railbar/releases/tag/v1.2.0",
          "assets": [
            {
              "name": "Railbar.dmg",
              "browser_download_url": "https://github.com/mosdevstudio/railbar/releases/download/v1.2.0/Railbar.dmg"
            }
          ]
        }
        """.data(using: .utf8)!

        let update = UpdateChecker.parseUpdate(from: json, currentVersion: "1.1.0")
        #expect(update?.version == "1.2.0")
        #expect(update?.downloadURL.lastPathComponent == "Railbar.dmg")
        #expect(UpdateChecker.parseUpdate(from: json, currentVersion: "1.2.0") == nil)
        #expect(UpdateChecker.parseUpdate(from: json, currentVersion: "2.0.0") == nil)
    }

    @Test("Decodes station stop dwell duration from arrival/departure or explicit duration")
    func decodeStopDwellDuration() throws {
        let json = """
        {
          "number": "6115",
          "stops": [
            {
              "code": "FRLPD",
              "label": "Lyon Part-Dieu",
              "arrival": { "date": "2026-12-28T10:00:00+01:00" },
              "departure": { "date": "2026-12-28T10:05:00+01:00" }
            },
            {
              "code": "FRAVG",
              "label": "Avignon TGV",
              "theoricDate": "2026-12-28T11:04:00+01:00",
              "duration": 180
            },
            {
              "code": "FRMSC",
              "label": "Marseille Saint-Charles",
              "theoricDate": "2026-12-28T11:40:00+01:00",
              "duration": 4
            }
          ]
        }
        """.data(using: .utf8)!

        let details = try JSONDecoder().decode(TrainDetailsResponse.self, from: json)
        #expect(details.stops[0].dwellMinutes == 5)
        #expect(details.stops[1].dwellMinutes == 3)
        #expect(details.stops[2].dwellMinutes == 4)
    }

    @Test("Computes window side (left/right) for nearby POI relative to train heading")
    func nearbyPOIWindowSide() {
        let poiJSON = """
        {"pois": [{"name": "Viaduc de Garabit", "coordinates": {"latitude": 45.0, "longitude": 4.1}}]}
        """.data(using: .utf8)!
        let poi = NearbyPOI.parse(from: poiJSON)
        #expect(poi?.latitude == 45.0)
        #expect(poi?.longitude == 4.1)

        // Train at (45.0, 4.0) heading North (0°): POI to the East (45.0, 4.1) is on the right
        #expect(poi?.windowSide(fromLatitude: 45.0, longitude: 4.0, heading: 0) == .right)
        // Heading South (180°): same POI is on the left
        #expect(poi?.windowSide(fromLatitude: 45.0, longitude: 4.0, heading: 180) == .left)
        // Heading directly East (90°): POI is dead ahead -> nil
        #expect(poi?.windowSide(fromLatitude: 45.0, longitude: 4.0, heading: 90) == nil)
    }

    @Test("Evaluates SNCF G30 delay guarantee eligibility and formats claim summary")
    func g30DelayGuarantee() {
        #expect(!G30Claim.isEligible(delayMinutes: 29))
        #expect(G30Claim.isEligible(delayMinutes: 30))
        #expect(G30Claim.isEligible(delayMinutes: 45))
        #expect(G30Claim.compensationPercent(for: 29) == nil)
        #expect(G30Claim.compensationPercent(for: 30) == 25)
        #expect(G30Claim.compensationPercent(for: 120) == 50)
        #expect(G30Claim.compensationPercent(for: 180) == 75)
        #expect(G30Claim.claimURLFR.absoluteString.hasSuffix("demande-et-reclamation/?path=%2FTR"))
        #expect(G30Claim.claimURLEN.absoluteString.hasSuffix("request-and-claim/?path=%2FTR"))

        let summary = G30Claim.summaryText(
            trainLabel: "TGV INOUI 6115",
            origin: "Paris Gare de Lyon",
            destination: "Avignon TGV",
            date: Date(timeIntervalSince1970: 1_798_416_000),
            delayMinutes: 35,
            bookingReference: "ABC123"
        )
        #expect(summary.contains("TGV INOUI 6115"))
        #expect(summary.contains("Paris Gare de Lyon → Avignon TGV"))
        #expect(summary.contains("+35 min"))
        #expect(summary.contains("ABC123"))
    }

    @Test("Rejects invalid dwell durations, null-island POI coordinates, and parses fractional ISO8601")
    func defensiveParsingEdgeCases() throws {
        let stopJSON = """
        {
          "number": "6115",
          "stops": [
            {
              "code": "A",
              "label": "Zero",
              "theoricDate": "2026-12-28T10:00:00.250Z",
              "duration": 0
            },
            {
              "code": "B",
              "label": "Corrupt",
              "theoricDate": "2026-12-28T11:00:00+01:00",
              "duration": 99999
            }
          ]
        }
        """.data(using: .utf8)!

        let details = try JSONDecoder().decode(TrainDetailsResponse.self, from: stopJSON)
        #expect(details.stops[0].theoricDate != nil)
        #expect(details.stops[0].dwellMinutes == nil)
        #expect(details.stops[1].dwellMinutes == nil)

        let nullIslandPOI = NearbyPOI.parse(from: #"{"name":"Bad","latitude":0,"longitude":0}"#.data(using: .utf8)!)
        #expect(nullIslandPOI?.latitude == nil)
        #expect(nullIslandPOI?.longitude == nil)

        let outOfBoundsPOI = NearbyPOI.parse(from: #"{"name":"OOB","latitude":120,"longitude":4.0}"#.data(using: .utf8)!)
        #expect(outOfBoundsPOI?.latitude == nil)
        #expect(outOfBoundsPOI?.windowSide(fromLatitude: 45.0, longitude: 4.0, heading: 0) == nil)
    }

    @Test("Keeps unreached stops active when train is stalled with lagging router times and GTFS-RT delay")
    func stalledTrainWithLaggingRouterTimes() {
        let iso = ISO8601DateFormatter()
        let now = iso.date(from: "2026-12-28T19:47:00+01:00")!
        let stops = [
            TrainStop(
                code: "FRNAR",
                label: "Narbonne",
                theoricDate: iso.date(from: "2026-12-28T18:00:00+01:00"),
                realDate: iso.date(from: "2026-12-28T18:10:00+01:00"),
                isDelayed: true,
                delayMinutes: 10,
                progress: StopProgress(progressPercentage: 30, traveledDistance: 18_000, remainingDistance: 42_000)
            ),
            TrainStop(
                code: "FRCAR",
                label: "Carcassonne",
                theoricDate: iso.date(from: "2026-12-28T18:31:00+01:00"),
                realDate: iso.date(from: "2026-12-28T18:41:00+01:00"),
                isDelayed: true,
                delayMinutes: 10,
                progress: StopProgress(progressPercentage: 0, traveledDistance: 0, remainingDistance: 91_000)
            ),
            TrainStop(
                code: "FRXYT",
                label: "Toulouse Matabiau",
                theoricDate: iso.date(from: "2026-12-28T19:16:00+01:00"),
                realDate: iso.date(from: "2026-12-28T19:26:00+01:00"),
                isDelayed: true,
                delayMinutes: 10,
                progress: StopProgress(progressPercentage: 0, traveledDistance: 0, remainingDistance: 50_000)
            ),
            TrainStop(
                code: "FRMON",
                label: "Montauban",
                theoricDate: iso.date(from: "2026-12-28T19:58:00+01:00"),
                realDate: iso.date(from: "2026-12-28T20:08:00+01:00"),
                isDelayed: true,
                delayMinutes: 10
            )
        ]

        let details = TrainDetailsResponse(number: "4764", carrier: "INTERCITÉS", stops: stops)
        let built = TrainSnapshot.build(gps: nil, details: details, connection: nil, portalKind: .intercites, now: now)
        #expect(built.nextStop?.label == "Carcassonne")

        let merged = built.applyingRealtimeDelay(90)
        #expect(merged.nextStop?.label == "Carcassonne")
        #expect(merged.stops[0].delayMinutes == 10) // Narbonne already passed
        #expect(merged.stops[1].delayMinutes == 90) // Carcassonne updated to +90'
        #expect(merged.stops[2].delayMinutes == 90) // Toulouse updated to +90'
        #expect(merged.stops[3].delayMinutes == 90) // Montauban updated to +90'
    }

    @Test("Uses live GPS projection when onboard router hallucinates 100% progress on unreached stops")
    func gpsOverridesHallucinatedRouterProgress() {
        let iso = ISO8601DateFormatter()
        let now = iso.date(from: "2026-12-28T19:53:00+01:00")!
        let stops = [
            TrainStop(
                code: "FRXNA",
                label: "Narbonne",
                theoricDate: iso.date(from: "2026-12-28T18:00:00+01:00"),
                realDate: iso.date(from: "2026-12-28T18:10:00+01:00"),
                isDelayed: true,
                delayMinutes: 10,
                latitude: 43.1906,
                longitude: 3.0057,
                progress: StopProgress(progressPercentage: 100, traveledDistance: 52_964, remainingDistance: 0)
            ),
            TrainStop(
                code: "FRCCF",
                label: "Carcassonne",
                theoricDate: iso.date(from: "2026-12-28T18:31:00+01:00"),
                realDate: iso.date(from: "2026-12-28T18:41:00+01:00"),
                isDelayed: true,
                delayMinutes: 10,
                latitude: 43.2180,
                longitude: 2.3518,
                progress: StopProgress(progressPercentage: 100, traveledDistance: 84_514, remainingDistance: 0)
            ),
            TrainStop(
                code: "FRXYT",
                label: "Toulouse Matabiau",
                theoricDate: iso.date(from: "2026-12-28T19:16:00+01:00"),
                realDate: iso.date(from: "2026-12-28T19:26:00+01:00"),
                isDelayed: true,
                delayMinutes: 10,
                latitude: 43.6112,
                longitude: 1.4536,
                progress: StopProgress(progressPercentage: 44.7, traveledDistance: 122_955, remainingDistance: 152_132)
            ),
            TrainStop(
                code: "FRXMW",
                label: "Montauban Ville Bourbon",
                theoricDate: iso.date(from: "2026-12-28T19:58:00+01:00"),
                realDate: iso.date(from: "2026-12-28T20:08:00+01:00"),
                isDelayed: true,
                delayMinutes: 10,
                latitude: 44.0144,
                longitude: 1.3415,
                progress: StopProgress(progressPercentage: 0, traveledDistance: 0, remainingDistance: 107_851)
            )
        ]

        // Real GPS between Narbonne and Carcassonne
        let gps = TrainGPSResponse(
            success: true,
            fix: 3,
            timestamp: FlexibleDouble(now.timeIntervalSince1970),
            latitude: FlexibleDouble(43.208609),
            longitude: FlexibleDouble(2.866308),
            altitude: FlexibleDouble(35),
            speed: FlexibleDouble(22.9),
            heading: nil
        )
        let details = TrainDetailsResponse(number: "4764", carrier: "INTERCITÉS", stops: stops)
        let snap = TrainSnapshot.build(gps: gps, details: details, connection: nil, portalKind: .intercites, now: now)
            .applyingRealtimeDelay(90)

        #expect(snap.nextStop?.label == "Carcassonne")
        #expect(snap.stops[0].delayMinutes == 10) // Narbonne passed
        #expect(snap.stops[1].delayMinutes == 90) // Carcassonne upcoming (+90')
        #expect(snap.stops[2].delayMinutes == 90) // Toulouse upcoming (+90')
        #expect(snap.stops[3].delayMinutes == 90) // Montauban upcoming (+90')

        // Personal leg Narbonne -> Toulouse must NOT report 100% when GPS is still before Carcassonne
        let personal = snap.personalMetrics(originCode: "FRXNA", destinationCode: "FRXYT")
        #expect(personal != nil)
        #expect((personal?.progressPercent ?? 100) < 90)
        #expect((personal?.remainingDistanceKm ?? 0) > 50)
    }

    @Test("Selects the physically active split ticket on the same delayed train")
    func selectActiveSplitTicket() {
        let iso = ISO8601DateFormatter()
        let now = iso.date(from: "2026-12-28T20:00:00+01:00")!
        let stops = [
            TrainStop(code: "FRMPL", label: "Montpellier Saint-Roch", theoricDate: nil, realDate: nil),
            TrainStop(code: "FRCCF", label: "Carcassonne", theoricDate: nil, realDate: nil),
            TrainStop(code: "FRXYT", label: "Toulouse Matabiau", theoricDate: nil, realDate: nil),
            TrainStop(code: "FRXMW", label: "Montauban", theoricDate: nil, realDate: nil),
            TrainStop(code: "FRBOJ", label: "Bordeaux Saint-Jean", theoricDate: nil, realDate: nil)
        ]

        let ticket1 = CalendarSeatCandidate(
            info: CalendarSeatInfo(coachNumber: 5, seatNumber: "22", travelClass: "2", originCode: "FRMPL", destinationCode: "FRXYT", eventTitle: "Montpellier → Toulouse"),
            startDate: iso.date(from: "2026-12-28T17:11:00+01:00")!,
            endDate: iso.date(from: "2026-12-28T19:16:00+01:00")!
        )
        let ticket2 = CalendarSeatCandidate(
            info: CalendarSeatInfo(coachNumber: 1, seatNumber: "95", travelClass: "1", originCode: "FRXYT", destinationCode: "FRBOJ", eventTitle: "Toulouse → Bordeaux"),
            startDate: iso.date(from: "2026-12-28T19:22:00+01:00")!,
            endDate: iso.date(from: "2026-12-28T21:52:00+01:00")!
        )

        // At 20:00 with +90' delay, train is still before Carcassonne (idx 1) -> must keep Ticket 1 (Montpellier -> Toulouse)
        let beforeToulouse = CalendarTicketParser.selectActiveSeat(
            candidates: [ticket2, ticket1],
            stops: stops,
            nextStopIndex: 1,
            now: now
        )
        #expect(beforeToulouse?.coachNumber == 5)
        #expect(beforeToulouse?.destinationCode == "FRXYT")

        // Once train passes Toulouse (nextStopIndex = 3, Montauban) -> switches to Ticket 2 (Toulouse -> Bordeaux)
        let afterToulouse = CalendarTicketParser.selectActiveSeat(
            candidates: [ticket2, ticket1],
            stops: stops,
            nextStopIndex: 3,
            now: now
        )
        #expect(afterToulouse?.coachNumber == 1)
        #expect(afterToulouse?.destinationCode == "FRBOJ")
    }

    @Test("Keeps current station highlighted while train is stopped at platform (0 km/h)")
    func keepsCurrentStationHighlightedWhileStoppedAtPlatform() {
        let iso = ISO8601DateFormatter()
        let now = iso.date(from: "2026-12-28T21:06:00+01:00")!
        let stops = [
            TrainStop(code: "FRCCF", label: "Carcassonne", theoricDate: nil, realDate: nil, latitude: 43.2180, longitude: 2.3518),
            TrainStop(code: "FRXYT", label: "Toulouse Matabiau", theoricDate: nil, realDate: nil, latitude: 43.6112, longitude: 1.4536),
            TrainStop(code: "FRXMW", label: "Montauban", theoricDate: nil, realDate: nil, latitude: 44.0144, longitude: 1.3415)
        ]

        // Stopped at Toulouse platform (100m north-west toward Montauban, 0 km/h)
        let stoppedGPS = TrainGPSResponse(
            success: true, fix: 3, timestamp: FlexibleDouble(now.timeIntervalSince1970),
            latitude: FlexibleDouble(43.6120), longitude: FlexibleDouble(1.4530),
            altitude: nil, speed: FlexibleDouble(0), heading: nil
        )
        let details = TrainDetailsResponse(number: "4764", carrier: "INTERCITÉS", stops: stops)
        let stoppedSnap = TrainSnapshot.build(gps: stoppedGPS, details: details, connection: nil, portalKind: .intercites, now: now)
        #expect(stoppedSnap.nextStop?.label == "Toulouse Matabiau")

        // Once departing Toulouse at 45 km/h -> advances to Montauban
        let departingGPS = TrainGPSResponse(
            success: true, fix: 3, timestamp: FlexibleDouble(now.timeIntervalSince1970),
            latitude: FlexibleDouble(43.6120), longitude: FlexibleDouble(1.4530),
            altitude: nil, speed: FlexibleDouble(12.5), heading: nil
        )
        let departingSnap = TrainSnapshot.build(gps: departingGPS, details: details, connection: nil, portalKind: .intercites, now: now)
        #expect(departingSnap.nextStop?.label == "Montauban")
    }

    @Test("Restores cached route stops when onboard router wipes /train/details after scheduled arrival")
    func restoresCachedRouteAfterRouterWipe() {
        let iso = ISO8601DateFormatter()
        let now = iso.date(from: "2026-12-28T23:04:00+01:00")!
        let cachedStops = [
            TrainStop(
                code: "FRXMR",
                label: "Marmande",
                theoricDate: iso.date(from: "2026-12-28T21:03:00+01:00"),
                realDate: iso.date(from: "2026-12-28T21:13:00+01:00"),
                latitude: 44.5031,
                longitude: 0.1681
            ),
            TrainStop(
                code: "FRBOJ",
                label: "Bordeaux Saint-Jean",
                theoricDate: iso.date(from: "2026-12-28T21:52:00+01:00"),
                realDate: iso.date(from: "2026-12-28T22:02:00+01:00"),
                latitude: 44.8259,
                longitude: -0.5567
            )
        ]

        // Router wiped details (`stops: []`, `number: nil`), only GPS remains live at Marmande
        let gps = TrainGPSResponse(
            success: true, fix: 3, timestamp: FlexibleDouble(now.timeIntervalSince1970),
            latitude: FlexibleDouble(44.5032), longitude: FlexibleDouble(0.1682),
            altitude: FlexibleDouble(22.5), speed: FlexibleDouble(0), heading: nil
        )
        let wipedDetails = TrainDetailsResponse(number: nil, carrier: nil, stops: [])
        let wipedSnap = TrainSnapshot.build(gps: gps, details: wipedDetails, connection: nil, portalKind: .intercites, now: now)
        #expect(wipedSnap.stops.isEmpty)

        let restored = wipedSnap
            .restoringCachedRoute(trainLabel: "Intercités 4764", stops: cachedStops)
            .applyingRealtimeDelay(120)
        #expect(restored.trainLabel == "Intercités 4764")
        #expect(restored.stops.count == 2)
        #expect(restored.nextStop?.label == "Marmande")
        #expect(restored.delayMinutes == 120)
        #expect(G30Claim.compensationPercent(for: restored.delayMinutes) == 50)
    }

    @Test("Persists route cache across restarts and expires after 6 hours")
    func persistentRouteCacheRoundTripAndExpiry() {
        let suiteName = "railbar.test.cachedRoute.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let now = Date(timeIntervalSince1970: 1_798_495_000)
        let stops = [
            TrainStop(code: "FRXMR", label: "Marmande", theoricDate: now, realDate: now, latitude: 44.5031, longitude: 0.1681, dwellMinutes: 2),
            TrainStop(code: "FRBOJ", label: "Bordeaux Saint-Jean", theoricDate: now.addingTimeInterval(2400), realDate: now.addingTimeInterval(2400), latitude: 44.8259, longitude: -0.5567)
        ]

        CachedRoute.save(portalKind: .intercites, trainLabel: "Intercités 4764", stops: stops, now: now, defaults: defaults)

        let loaded = CachedRoute.load(for: .intercites, now: now.addingTimeInterval(2 * 3600), defaults: defaults)
        #expect(loaded?.trainLabel == "Intercités 4764")
        #expect(loaded?.stops.count == 2)
        #expect(loaded?.stops[0].dwellMinutes == 2)

        // Different portal kind does not match
        #expect(CachedRoute.load(for: .tgv, now: now.addingTimeInterval(60), defaults: defaults) == nil)
        // Expired after 6 hours
        #expect(CachedRoute.load(for: .intercites, now: now.addingTimeInterval(7 * 3600), defaults: defaults) == nil)
    }
}
