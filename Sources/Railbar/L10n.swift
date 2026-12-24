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
    static var styleSpeedAndETA: String { tr("Vitesse & durée", "Speed & ETA") }
    static var styleSpeedAndPercent: String { tr("Vitesse & %", "Speed & %") }
    static var styleCompact: String { tr("Icône seule", "Icon only") }

    // Journey scope
    static var scopePersonal: String { tr("Mon trajet", "My trip") }
    static var scopeGlobal: String { tr("Trajet global", "Full route") }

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

    // Odometers & timeline
    static var departure: String { tr("Départ", "Departure") }
    static var arrival: String { tr("Arrivée", "Arrival") }
    static var remaining: String { tr("RESTANT", "REMAINING") }
    static var distance: String { tr("DISTANCE", "DISTANCE") }
    static var progress: String { tr("PROGRESSION", "PROGRESS") }
    static var stopBadge: String { tr("DESCENTE", "YOUR STOP") }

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
        tr("Affichage dans la barre des menus", "Menu bar display")
    }
    static var helpRefresh: String { tr("Actualiser maintenant", "Refresh now") }
    static var helpQuit: String { tr("Quitter Railbar", "Quit Railbar") }
}
