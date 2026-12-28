import Foundation

/// Lightweight automatic French / English localization following macOS system language.
enum L10n {
    static var isFrench: Bool {
        Locale.preferredLanguages.first?.lowercased().hasPrefix("fr") == true
    }

    static func tr(_ fr: String, _ en: String) -> String {
        isFrench ? fr : en
    }

    // Menu bar display styles
    static var styleSpeedAndETA: String { tr("Vitesse & temps restant", "Speed & remaining time") }
    static var styleETAOnly: String { tr("Temps restant seul", "Remaining time only") }
    static var styleArrivalTime: String { tr("Heure d'arrivée", "Arrival time") }
    static var styleSpeedOnly: String { tr("Vitesse seule", "Speed only") }
    static var styleSpeedAndPercent: String { tr("Vitesse & %", "Speed & %") }
    static var styleCompact: String { tr("Icône seule", "Icon only") }

    // Journey scope & visual modes
    static var scopePersonal: String { tr("Mon trajet", "My trip") }
    static var scopeGlobal: String { tr("Trajet global", "Full route") }
    static var view3D: String { "3D" }
    static var viewMap: String { tr("CARTE", "MAP") }

    // Sub-tabs
    static var tabStops: String { tr("Gares", "Stops") }
    static var tabMenu: String { tr("Menu", "Menu") }
    static var tabStats: String { tr("Stats", "Stats") }

    // Status & header
    static var onTime: String { tr("À L'HEURE", "ON TIME") }
    static func delayMinutes(_ m: Int) -> String { tr("RETARD +\(m) MIN", "DELAY +\(m) MIN") }
    static var offWifi: String { tr("HORS WI-FI", "OFF WI-FI") }
    static var searchingTitle: String { tr("RECHERCHE DU PORTAIL", "SEARCHING PORTAL") }
    static var searchingSubtitle: String {
        tr("Connexion au portail embarqué SNCF en cours…", "Connecting to the onboard SNCF portal…")
    }

    // Offline diagnostics
    static var offlineDeniedTitle: String { tr("ACCÈS CALENDRIER REFUSÉ", "CALENDAR ACCESS DENIED") }
    static var offlineDeniedSubtitle: String {
        tr(
            "Non connecté au Wi-Fi SNCF et accès à Calendrier Apple refusé.",
            "Not connected to SNCF Wi-Fi and Apple Calendar access is denied."
        )
    }
    static var offlineNotAuthTitle: String { tr("HORS WI-FI SNCF", "OFF SNCF WI-FI") }
    static var offlineNotAuthSubtitle: String {
        tr(
            "Non connecté au Wi-Fi SNCF. Autorisez Calendrier Apple pour suivre vos trajets hors Wi-Fi.",
            "Not connected to SNCF Wi-Fi. Allow Apple Calendar to track trips off Wi-Fi."
        )
    }
    static var offlineNoEventTitle: String { tr("AUCUN TRAIN EN COURS", "NO ACTIVE TRAIN") }
    static var offlineNoEventSubtitle: String {
        tr(
            "Non connecté au Wi-Fi SNCF et aucun trajet détecté dans Calendrier Apple.",
            "Not connected to SNCF Wi-Fi and no active trip found in Apple Calendar."
        )
    }
    static var allowCalendar: String { tr("AUTORISER CALENDRIER", "ALLOW CALENDAR") }
    static var openSettings: String { tr("OUVRIR RÉGLAGES", "OPEN SETTINGS") }

    // Seat & dossier fallback
    static func coach(_ n: Int) -> String { tr("Voiture \(n)", "Coach \(n)") }
    static func seat(_ s: String) -> String { tr("Place \(s)", "Seat \(s)") }
    static func travelClass(_ cls: String) -> String {
        if isFrench {
            return cls == "1" ? "1re cl." : "\(cls)e cl."
        }
        return cls == "1" ? "1st cl." : "2nd cl."
    }
    static func bookingRef(_ ref: String) -> String { tr("Dossier \(ref)", "Booking \(ref)") }
    static var calendarDeniedShort: String { tr("Accès Calendrier refusé", "Calendar access denied") }
    static var calendarNotAuthShort: String { tr("Calendrier non autorisé", "Calendar not authorized") }
    static var notInCalendar: String { tr("Absent du Calendrier", "Not in Calendar") }
    static var settingsButton: String { tr("RÉGLAGES", "SETTINGS") }
    static var calendarButton: String { tr("CALENDRIER", "CALENDAR") }
    static var dossierButton: String { tr("DOSSIER", "BOOKING") }
    static var dossierPlaceholder: String { tr("Code dossier", "Booking ref") }
    static var lastNamePlaceholder: String { tr("Nom", "Last name") }
    static var dossierNotFound: String {
        tr("Dossier introuvable sur le portail du train.", "Booking not found on the train portal.")
    }

    // Coverage radar
    static var wifiStable: String { tr("Réseau stable", "Signal stable") }
    static func weakZoneIn(_ minutes: Int) -> String {
        tr("Zone faible dans ~\(minutes) min", "Weak signal in ~\(minutes) min")
    }
    static var weakZoneNow: String { tr("Zone faible en cours", "Weak signal zone") }

    // Connections & Stats
    static func connectionsAt(_ station: String) -> String {
        tr("Départs à \(station)", "Departures from \(station)")
    }
    static var noConnections: String {
        tr("Aucune correspondance publiée par le portail.", "No live departures published by the portal.")
    }
    static func platform(_ p: String) -> String { tr("Voie \(p)", "Plat. \(p)") }
    static var statMaxSpeed: String { tr("VITESSE MAX", "MAX SPEED") }
    static var statAvgSpeed: String { tr("MOYENNE", "AVERAGE") }
    static var statAltitude: String { tr("ALTITUDE", "ALTITUDE") }
    static var statTraveled: String { tr("PARCOURU", "TRAVELED") }
    static func wifiDevicesTitle(for portal: SNCFPortalKind) -> String {
        switch portal {
        case .intercites: return tr("Wi-Fi voiture", "Coach Wi-Fi")
        case .tgv, .ouigo: return tr("Wi-Fi à bord", "Onboard Wi-Fi")
        }
    }
    static func wifiDevicesCount(_ count: Int) -> String {
        if isFrench {
            return count <= 1 ? "\(count) appareil" : "\(count) appareils"
        }
        return count == 1 ? "\(count) device" : "\(count) devices"
    }

    // Onboard services (bar, trolley, POI)
    static var barCar: String { tr("Voiture-bar", "Bar car") }
    static var barCalm: String { tr("Calme", "Quiet") }
    static var barModerate: String { tr("Modérée", "Moderate") }
    static var barBusy: String { tr("Forte affluence", "Busy") }
    static var barClosed: String { tr("Fermé", "Closed") }
    static var foodTrolley: String { tr("Chariot ambulant", "Food trolley") }
    static func inCoach(_ n: Int) -> String { tr("Voiture \(n)", "Coach \(n)") }
    static var nearbyLabel: String { tr("À proximité", "Passing near") }
    static var windowLeft: String { tr("← GAUCHE", "← LEFT") }
    static var windowRight: String { tr("DROITE →", "RIGHT →") }

    // Station dwell duration
    static func dwellHelp(_ minutes: Int) -> String {
        tr("Arrêt de \(minutes) min en gare", "\(minutes) min station stop")
    }

    // SNCF G30 delay guarantee
    static func g30BannerTitle(percent: Int) -> String {
        tr("Indemnisation retard · \(percent) %", "Delay refund · \(percent)%")
    }
    static var g30ClaimButton: String { tr("RÉCLAMER", "CLAIM") }
    static var g30NotifTitle: String { tr("Indemnisation retard disponible", "Delay refund available") }
    static func g30NotifBody(_ train: String, delay: Int, destination: String) -> String {
        tr(
            "Votre \(train) affiche +\(delay) min vers \(destination). Ouvrez Railbar pour réclamer.",
            "Your \(train) is delayed +\(delay) min to \(destination). Open Railbar to claim."
        )
    }
    static var helpG30Claim: String {
        tr("Copie les infos du trajet et ouvre le formulaire Garantie 30 min SNCF", "Copies trip details and opens the SNCF 30-min Guarantee claim form")
    }

    // Notifications & Launch at login
    static var arrivalAlertMenu: String { tr("Alerte 10 min avant descente", "Alert 10 min before stop") }
    static var launchAtLoginMenu: String { tr("Lancer au démarrage", "Launch at login") }
    static var autoHideMenu: String { tr("Masquer hors trajet", "Hide when no train is active") }
    static var calendarLookaheadMenu: String { tr("Afficher le train avant départ", "Show train before departure") }
    static var lookahead30m: String { tr("30 min avant", "30 min before") }
    static var lookahead1h: String { tr("1 heure avant", "1 hour before") }
    static var lookahead2h: String { tr("2 heures avant", "2 hours before") }
    static var lookahead4h: String { tr("4 heures avant", "4 hours before") }
    static var lookaheadSameDay: String { tr("Dès le jour même", "Same day") }
    static func arrivalNotifTitle(_ station: String) -> String {
        tr("Descente à \(station)", "Arriving at \(station)")
    }
    static func arrivalNotifBody(_ minutes: Int, train: String) -> String {
        tr("Votre \(train) arrive dans \(minutes) min.", "Your \(train) arrives in \(minutes) min.")
    }

    // Updates & feedback
    static var checkUpdatesMenu: String { tr("Vérifier les mises à jour…", "Check for updates…") }
    static var feedbackMenu: String { tr("Signaler un bug / Suggestion…", "Report a bug / Suggestion…") }
    static func updateAvailable(_ version: String) -> String {
        tr("v\(version) disponible", "v\(version) available")
    }
    static var updateButton: String { tr("METTRE À JOUR", "UPDATE") }

    // Bar menu & stock
    static var barMenuTitle: String { tr("Carte du bar", "Bar menu") }
    static var soldOut: String { tr("Épuisé", "Sold out") }
    static func barAvailableCount(_ available: Int, _ total: Int) -> String {
        tr("\(available)/\(total) dispo", "\(available)/\(total) avail.")
    }

    // Odometers & timeline
    static var departure: String { tr("Départ", "Departure") }
    static var arrival: String { tr("Arrivée", "Arrival") }
    static var remaining: String { tr("RESTANT", "REMAINING") }
    static var distance: String { tr("DISTANCE", "DISTANCE") }
    static var progress: String { tr("PROGRESSION", "PROGRESS") }

    // Tooltips
    static var helpOpenCalendarSettings: String {
        tr("Ouvrir Réglages Système → Calendriers", "Open System Settings → Calendars")
    }
    static var helpSyncCalendar: String {
        tr("Synchroniser la place et la descente depuis Calendrier Apple", "Sync seat and destination from Apple Calendar")
    }
    static var helpDossierFallback: String {
        tr("Renseigner votre code dossier et nom sans utiliser Calendrier", "Enter booking code and last name without Calendar")
    }
    static var helpSetDestination: String {
        tr("Définir comme gare de descente", "Set as destination stop")
    }
    static var helpMenuBarDisplay: String {
        tr("Réglages Railbar", "Railbar settings")
    }
    static var helpFlipConsist: String {
        tr("Inverser le sens de la rame (voiture 1 en tête / en queue)", "Flip train orientation (coach 1 front / rear)")
    }
    static var helpRefresh: String { tr("Actualiser maintenant", "Refresh now") }
    static var helpQuit: String { tr("Quitter Railbar", "Quit Railbar") }
}
