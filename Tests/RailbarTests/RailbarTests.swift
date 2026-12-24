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
        let arrivalEvent = varint((1 << 3) | 0) + varint(300) // delay = 300s (5 min)
        let stopTimeUpdate = lenDelim(2, arrivalEvent)
        let tripUpdate = lenDelim(1, tripDesc) + lenDelim(2, stopTimeUpdate)
        let entity = lenDelim(3, tripUpdate)
        let feedMessage = lenDelim(2, entity)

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
}
