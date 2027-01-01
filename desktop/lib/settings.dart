import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'flaresolverr.dart';
import 'paths.dart';

/// Local, on-device settings (API tokens / logins). Stored as settings.json in the app's own
/// folder (see paths.dart) — never committed to the repo.
class AppSettings extends ChangeNotifier {
  String discogsToken = '';
  String torboxToken = '';
  String lastfmKey = '';

  /// Je gebruikersnaam op Last.fm: daarmee leest de app je openbare luistergeschiedenis (zie `lastfm.dart`). Geen
  /// geheim — wie je profiel kent, ziet hetzelfde.
  String lastfmGebruiker = '';

  /// De sleutel waarmee de app een getypte zin in een radio-opdracht laat omzetten.
  ///
  /// Leeg is de gewone toestand: zonder deze sleutel werkt alles behalve "maak me een radio met ...".
  /// Zie `ai.dart` — het gaat om één aanroep per radio, van een paar honderd tekens.
  String anthropicKey = '';

  /// De werkruimte waarin de AI-vraag gesteld wordt, of leeg.
  ///
  /// **Alleen nodig bij een sleutel die aan een PERSOON hangt in plaats van aan een werkruimte.** Die
  /// weigert een verzoek zonder werkruimte-id, en zegt dat ook met zoveel woorden. Een gewone sleutel
  /// uit de console heeft dit niet nodig, en dan hoort er ook geen kopregel meegestuurd te worden —
  /// vandaar leeg als normale toestand en niet een of ander standaardwaarde.
  ///
  /// Geen geheim, en daarom bewust NIET in [_filled]: die telling beschermt inloggegevens tegen een
  /// settingsbestand dat er minder bevat dan de reservekopie.
  String anthropicWorkspace = '';

  /// AcoustID application key, from acoustid.org/new-application. Free, and only needed for records
  /// no catalogue can name by title — the compilations. Everything else fingerprinting does happens
  /// on this machine and needs no key at all.
  String acoustidKey = '';

  /// Je eigen (premium) sleutel van TheAudioDB, van je profiel op theaudiodb.com. Leeg = de gratis
  /// sleutel: hoezen en scans komen dan wél, de volle tracklijst niet — zie `audiodb.dart`.
  String audiodbKey = '';
  String soulseekUser = '';
  String soulseekPass = '';
  /// Port we LISTEN on for incoming Soulseek peers. Soulseek only delivers a firewalled peer's
  /// search results if we are reachable, so 0 (= don't listen) loses most results. Use the same
  /// port the native client uses, since the router already forwards it.
  int soulseekPort = 0;
  String rutrackerUser = '';
  String rutrackerPass = '';

  /// De koekjes voor RuTracker, als één regel zoals een browser ze stuurt.
  ///
  /// Hier stond alleen `bb_session=…` uit een eigen aanmelding. Dat kan niet meer: RuTracker staat
  /// sinds 23-08-2026 achter een Cloudflare-uitdaging die de aanmelding al bij de deur tegenhoudt
  /// (403 met `Cf-Mitigated: challenge`, gemeten). Wat er nu in hoort is wat je browser stuurt —
  /// `cf_clearance=…; bb_session=…` — geplakt uit een browser die de uitdaging zelf heeft opgelost.
  String rutrackerCookie = '';

  /// Het browserkenmerk dat bij [rutrackerCookie] hoort.
  ///
  /// Cloudflare bindt `cf_clearance` aan het IP-adres ÉN aan de User-Agent die hem kreeg. Sturen we
  /// een ander kenmerk mee, dan is het koekje meteen waardeloos — vandaar dat dit erbij bewaard
  /// wordt in plaats van dat de app zelf iets verzint.
  String rutrackerUa = '';

  /// Het adres van je eigen Torznab-dienst (Jackett of Prowlarr), zonder pad.
  ///
  /// **Waarom dit erbij hoort.** De bronnen in deze app staan vast in de code. Valt er een om — en
  /// dat gebeurt met trackers om de paar maanden — dan is er een nieuwe bouw nodig om hem te
  /// vervangen. Dat is de verkeerde volgorde: jij merkt het, en jij moet wachten.
  ///
  /// Torznab is de standaard die Jackett en Prowlarr spreken. Die draaien op je pc, jij zet daar de
  /// indexers in die op dát moment werken, en de app praat met één adres. Valt er een site om, dan
  /// vervang je hem daar — zonder mij.
  ///
  /// Leeg = uit. Dan verandert er niets aan wat de app al deed.
  String torznabUrl = '';

  /// De API-sleutel van die dienst. Staat bij Jackett rechtsboven op zijn eigen pagina.
  String torznabKey = '';

  /// Wie de torrent binnenhaalt: `auto`, `torbox` of `lokaal`.
  ///
  /// **Waarom deze keuze bestaat.** TorBox haalt de torrent aan zijn kant op, dus jouw IP komt nooit
  /// in de zwerm — dat is de hele reden om een debrid-dienst te gebruiken. Maar op 23-08-2026 lag hun
  /// API er een uur uit en kwam er niets binnen, terwijl dezelfde plaat in µTorrent op 6 MB/s liep.
  ///
  /// `auto` doet het verstandige: wat TorBox al klaar heeft staan komt via TorBox (dat is meteen
  /// klaar), en de rest gaat lokaal — daar is TorBox toch traag in, want die moet dan zelf eerst de
  /// hele torrent ophalen. Gemeten met B.B.E. — Seven Days And One Week: lokaal 26 MB in 73 s uit een
  /// zwerm van drie seeders, tegenover een TorBox die die dag helemaal niet antwoordde.
  String torrentMotor = 'auto';

  /// Waar FlareSolverr luistert. Leeg betekent: niet gebruiken.
  ///
  /// **Waarvoor.** RuTracker staat achter Cloudflare, en het `cf_clearance`-koekje dat daar langs
  /// komt verloopt — gebonden aan IP én User-Agent. Tot nu toe betekende dat plakwerk uit Chrome
  /// (zie `RuTrackerService.gebruikPlaksel`): netwerktab open, "Kopieer als cURL", plakken. Met dit
  /// adres ingevuld haalt de app zelf een vers koekje zodra hij een 403 krijgt.
  String flaresolverrUrl = FlareSolverr.standaardAdres;

  /// Je API-sleutel van Redacted (Settings -> Access Settings -> Create an API key).
  ///
  /// Een besloten tracker die alleen over muziek gaat: elke uitgave is beschreven en de zwermen
  /// leven, in tegenstelling tot de open indexen waarvan de tellers maanden achterlopen. De sleutel
  /// is die van JOUW account; de app doet ermee wat jij met de hand ook zou doen.
  String redactedKey = '';

  /// Hoe lang de app na een download blijft delen, in uren. 0 is niet delen.
  ///
  /// **Op een besloten tracker is dit geen beleefdheid maar een regel.** Wat je binnenhaalt en nooit
  /// teruggeeft heet daar hit-and-run, en daar staat verlies van je account op. Bij een open bron
  /// (Pirate Bay, Knaben) maakt het niet uit en blijft alles zoals het was.
  int seedUren = 72;

  // TIDAL: client id/secret entered by the user; the rest is managed by the OAuth flow.
  String tidalClientId = '';
  String tidalClientSecret = '';
  String tidalAccessToken = '';
  String tidalRefreshToken = '';
  int tidalExpiry = 0; // epoch ms when the access token expires
  String tidalUserId = '';
  String tidalCountry = '';
  // Sharing this library with the Mac, the iPad and the Shield. The token is generated once and
  // then kept: it is what a paired device authenticates with, so regenerating it would silently
  // unpair everything.
  bool lanEnabled = true;
  int lanPort = 47820;

  /// De noodrem van uitlevering B: de versleutelde ingangen (47822, en 47821 als de deur naar buiten
  /// aan staat). Standaard aan. Uit = de toestellen vallen terug op 47820, thuis of via Tailscale.
  bool versleuteld = true;

  /// "Bereikbaar van buitenaf" (stap 7): de app zet zelf een deur in de modem (UPnP) naar 47821, de
  /// versleutelde ingang met de witte lijst. **Standaard uit**: een poort in de modem is jouw beslissing.
  bool deurNaarBuiten = false;
  String lanToken = '';

  /// This PC's own id in the cloud, so a device knows which machine it asked. Generated once and
  /// kept: changing it would orphan every grant handed out under the old one.
  String serverId = '';
  /// Where the music lives. Only the machine that owns the files sets this.
  String musicRoot = '';

  /// Let the PC look records up in the background instead of waiting for you to open them.
  ///
  /// Only the owner acts on this. Off means the app behaves as it did: the first visit to a record
  /// pays for the lookup, every visit after that is free.
  bool warmFacts = true;

  /// Wat je pc naar dit toestel stuurt als je hier muziek van hem afspeelt — thuis en onderweg.
  ///
  /// **Waarom dit per TOESTEL staat en niet meereist.** Een iPad op wifi en een telefoon op 4G
  /// willen een ander antwoord, en de pc heeft er niets over te zeggen. Daarom staan deze drie
  /// bewust niet in `_synced` (cloud/settings_sync.dart) en niet in `_config` (lan/server.dart) —
  /// dezelfde redenering die daar al bij `lanToken` en `musicRoot` staat.
  ///
  /// Als tekst bewaard, zoals elke keuze in dit bestand: er staat geen enkele Dart-enum in, en een
  /// naam overleeft het bijwerken van de app beter dan een volgnummer. Zie [Stroomstand].
  String stroomThuis = 'max';

  /// Zie [stroomThuis]. Standaard de cd-stand: onderweg is een 24/192 van vijf à zes megabit per
  /// seconde precies wat hapert, en het is ook nog je databundel.
  String stroomOnderweg = 'cd';

  /// In welke kwaliteit "Offline bewaren" een nummer op dit toestel zet: 'cd' (FLAC 16/44,1; wat al zo is, blijft het
  /// origineel) of 'origineel' (het bestand van de pc, bit-perfect). Saber, 27-10-2026: *"ik wil ook in cd kwaliteit kunnen
  /// opslaan offline gebruik op de gsm"* — een instelling, standaard cd. Per toestel, zoals de streamkwaliteit.
  String offlineKwaliteit = 'cd';

  /// Wat er op de pc binnenkomt, vanzelf op dit toestel (nieuw_op_toestel.dart; Saber, 02-11-2026: "direct lokaal kunnen
  /// opslaan op men gsm, ook buitenshuis en automatisch"). Standaard aan op een Android-gsm, uit op een iPad of Mac.
  bool nieuwOpToestel = Platform.isAndroid;

  /// Tot hoeveel GB op dit toestel (Saber: "met limiet van 150 GB"); vol = een waarschuwing.
  int nieuwOpToestelGB = 150;

  /// De hoezen en scans van de hele bibliotheek vooraf op dit toestel, thuis op wifi (scans_vooraf.dart; Saber,
  /// 02-11-2026). Standaard aan op elk toestel: ook op de Mac, de iPad en de Shield (Saber, 04-11-2026: daar toonde het
  /// albumscherm de getekende schijf in plaats van de cd, en begon een nummer met een lege cd). Een eigen sleutel
  /// (`scans_vooraf_alle`): de oude stond daar al bewaard als uit.
  bool scansVooraf = true;

  /// Het geluid en de trilling van papier als je in een boekje bladert (boekje/ritsel.dart; Saber, 31-12-2026).
  bool boekjeGeluid = true;

  /// Op de pc: kleine scans scherper tonen dan ze zijn (boekje/verscherpen.dart; Saber, 01-01-2027). De scan blijft bewaard.
  bool boekjeScherp = true;

  /// Mag de app zelf wisselen op grond van wifi of mobiel?
  ///
  /// Staat dit uit, dan geldt [stroomThuis] altijd en is er één stand en verder niets.
  bool stroomAdaptief = true;

  /// Langs welke weg dit toestel het laatst met de pc praatte ('thuis', 'tailscale', 'rechtstreeks'), over
  /// herstarts heen. Voor de streamkwaliteit bij een koude start, vóór de verbinding er is — zie
  /// `isOnderweg` in netsoort.dart.
  String laatsteWeg = '';

  /// Wat een tik op een nummer doet als er al een wachtrij is: 'vragen' (een keuzemenu), 'vervang', 'nu'
  /// (nu spelen, rest laten staan), 'hierna' of 'achteraan'. Per toestel. Zie `speelGetikt` in main.dart.
  String tikKeuze = 'vragen';

  /// In welke taal je inspreekt: 'nl' of 'en' (inspraak.dart). Per toestel.
  String inspraakTaal = 'nl';

  /// Het volume van de app (0–100), bewaard: een zone op afstand kan het zetten (Saber, 21-10-2026:
  /// "volume van de app"), en dan hoort het na een herstart nog zo te staan.
  double appVolume = 100;

  /// De gekozen zone ("Speelt op: … ▾"), als zone-id; leeg = dit toestel. Per toestel. Zie
  /// `GekozenZone` in zone_speler.dart.
  String gekozenZone = '';

  /// Hoeveel later dit toestel klinkt als het samen met andere speelt (ms; positief = later). Voor een
  /// toestel dat achter de rest aan klinkt (Bluetooth, een versterker via HDMI): naar links (stap 3.2).
  int samenVertragingMs = 0;

  /// Per speaker (renderer-id) hoeveel later hij klinkt dan hij zegt, als toestellen met hem meespelen (ms;
  /// de schuif "Sonos gelijkzetten", stap 3.3). Alleen op de pc: die stuurt de speakers.
  Map<String, int> samenSpeakerMs = {};

  /// Hoe de radio kiest: 'bekend', 'gemengd' of 'ontdekken' — zie `radiosmaak.dart`.
  ///
  /// Als tekst, om dezelfde reden als [stroomThuis]. Leeg of onbekend leest als 'gemengd': de radio
  /// zoals hij was voordat deze keuze bestond.
  String radioSmaak = 'gemengd';

  /// Gelijk volume: 'uit', 'normaal' (Gelijk, −14 LUFS) of 'luid' (Luider, −8). Per toestel — net
  /// als de stroomstand staat dit buiten `_synced` en `_config`. Zie `luidheid.dart`.
  String luidheid = 'normaal';

  /// Speelt een plaat op volgorde als geheel (de verschillen tussen de nummers blijven)?
  bool luidheidAlbum = true;

  /// Is de eenmalige aankondiging ("dit nummer speelt 6,2 dB zachter…") al gezien?
  bool luidheidUitgelegd = false;

  /// Is Luider op dit toestel al één keer naar Gelijk gezet ([luidheidThuis] in luidheid.dart; Saber, 28-12-2026)?
  bool luidheidThuisGedaan = false;

  /// Heeft Windows al één keer gezegd dat DebridMusic bij de klok blijft draaien? Zie `icoon_bij_de_klok.dart`.
  bool icoonUitgelegd = false;

  /// De mini-speler op deze pc: welke vorm, waar hij stond, en of hij open was. Zie `mini/mini_venster.dart`.
  Map<String, Object?> miniSpeler = {};

  /// Een nieuw nummer van Soulseek al laten klinken terwijl het binnenkomt (zie `groeistroom.dart`).
  /// Alleen op de pc, alleen FLAC. Een proef (20-10-2026): staat standaard aan, en is hier uit te zetten.
  bool vroegLuisteren = true;

  static File file() {
    return appFile('settings.json');
  }

  /// The last copy that parsed. This file holds the only passwords the app has and they exist
  /// nowhere else — so there is always a second one.
  static File backupFile() => appFile('settings.bak.json');

  /// Set when the file on disk exists but could not be read.
  ///
  /// While this is true [save] refuses to write. A truncated file used to parse as "every field is
  /// empty", and the next save — from a TIDAL token refresh, a rescan, anything — made that the
  /// truth. Reading a broken file is recoverable; overwriting a broken file with blanks is not.
  bool loadFailed = false;

  /// Why, in a sentence, for the settings screen to show.
  String loadError = '';

  /// A probe. [_testAll] builds a throwaway AppSettings to check one service without touching the
  /// real one; if anything down that path ever calls [save], it would write an object that has
  /// never seen your TIDAL tokens, your LAN token or your music folder straight over the real file.
  bool readOnly = false;

  Future<void> load() async {
    final f = file();
    final backup = backupFile();
    loadFailed = false;
    loadError = '';
    try {
      if (await f.exists()) {
        try {
          _apply(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
          // A file that parsed AND is at least as complete as the spare becomes the new spare.
          //
          // Parsing is not enough on its own. A file full of empty strings is perfectly valid JSON:
          // it loads without complaint, `loadFailed` stays false, and the spare is then replaced by
          // those blanks — so the protection against an unreadable file does nothing against a
          // readable file with nothing in it. That is exactly what a stray `AppSettings().save()`
          // produces, and it is the shape the near-miss on Windows would have taken.
          try {
            if (await _atLeastAsComplete(backup)) await f.copy(backup.path);
          } catch (_) {/* a spare we could not write is not a reason to fail the start */}
          notifyListeners();
          return;
        } catch (e) {
          loadError = '$e';
        }
      } else if (!await backup.exists()) {
        notifyListeners();
        return; // a first run, not a loss
      }

      // Gone, or there and unreadable. Either way the spare is what it is FOR.
      //
      // A missing file used to take the branch above and stop: "a first run, not a loss". But a
      // settings.json that has been deleted — a cleanup tool, a sync conflict, a restored profile —
      // is not a first run, and next to it sat a spare holding every token. The app started blank
      // and asked for credentials it already had. Worse, filling the dialog in then wrote a file
      // covering only the fields that dialog owns: the LAN token, the server id, the music folder
      // and the TIDAL tokens are not on it, so the "repair" completed the loss. Reading the spare
      // first means the object is whole by the time anyone presses Save.
      if (await backup.exists()) {
        try {
          _apply(jsonDecode(await backup.readAsString()) as Map<String, dynamic>);
          debugPrint(loadError.isEmpty
              ? 'settings.json is gone — recovered from settings.bak.json'
              : 'settings.json unreadable ($loadError) — recovered from settings.bak.json');
          // Recovered, so saving is safe again: what is in memory is a real set of settings.
          loadFailed = false;
          loadError = '';
          // Put the primary back, or every start from here on runs on the spare and the file the
          // user (and every other tool) looks at stays missing. Safe precisely because the object is
          // whole again — that is what the branch above just established.
          try {
            if (!await f.exists()) await backup.copy(f.path);
          } catch (_) {/* running from the spare still works; this is only tidiness */}
          notifyListeners();
          return;
        } catch (_) {/* both gone; fall through */}
      }

      // Nothing readable anywhere. Keep the broken file — it is the only trace of the passwords —
      // and refuse to save over it.
      loadFailed = true;
      debugPrint('settings.json unreadable and no usable backup: $loadError');
    } catch (e) {
      loadFailed = true;
      loadError = '$e';
    }
    notifyListeners();
  }

  /// How many credentials are actually filled in. The measure of "worth keeping".
  static int _filled(Map<String, dynamic> m) => [
        'discogs_token', 'torbox_token', 'lastfm_key', 'anthropic_key', 'acoustid_key', 'audiodb_key',
        'soulseek_user', 'soulseek_pass',
        'rutracker_user', 'rutracker_pass', 'tidal_client_id', 'tidal_client_secret',
        'tidal_refresh_token', 'lan_token', 'music_root',
      ].where((k) => (m[k] ?? '').toString().isNotEmpty).length;

  /// Is what was just loaded at least as complete as the spare on disk?
  ///
  /// Equal counts still refresh the spare, so ordinary edits keep it current. Only a file that has
  /// LOST credentials is refused — and then the older, fuller copy stays exactly where it is.
  Future<bool> _atLeastAsComplete(File backup) async {
    try {
      if (!await backup.exists()) return true;
      final old = jsonDecode(await backup.readAsString());
      if (old is! Map<String, dynamic>) return true;
      final before = _filled(old);
      final now = _filled(toJson());
      if (now >= before) return true;
      debugPrint('Keeping settings.bak.json: it holds $before credentials and this file has $now');
      return false;
    } catch (_) {
      return true; // an unreadable spare is worth replacing
    }
  }

  /// The user has typed their settings again and pressed Save, so writing is wanted after all.
  ///
  /// [save] refuses while [loadFailed] — the broken file is the only trace of the passwords, and
  /// blanks over it would be final. That protection has to end somewhere, and this is the somewhere:
  /// an explicit save from the settings screen, where the values on screen are the ones the user
  /// just entered rather than the empty defaults of a failed load.
  void forgetLoadFailure() {
    loadFailed = false;
    loadError = '';
  }

  /// Take a settings map as [toJson] produces it. Public so the account copy can be merged in
  /// without this file needing to know anything about Firestore.
  void applyJson(Map<String, dynamic> m) {
    _apply(m);
    notifyListeners();
  }

  void _apply(Map<String, dynamic> m) {
    {
        discogsToken = (m['discogs_token'] ?? '') as String;
        torboxToken = (m['torbox_token'] ?? '') as String;
        lastfmKey = (m['lastfm_key'] ?? '') as String;
        lastfmGebruiker = (m['lastfm_user'] ?? '') as String;
        anthropicKey = (m['anthropic_key'] ?? '') as String;
        anthropicWorkspace = (m['anthropic_workspace'] ?? '') as String;
        acoustidKey = (m['acoustid_key'] ?? '') as String;
        audiodbKey = (m['audiodb_key'] ?? '') as String;
        soulseekUser = (m['soulseek_user'] ?? '') as String;
        soulseekPass = (m['soulseek_pass'] ?? '') as String;
        soulseekPort = (m['soulseek_port'] ?? 0) as int;
        rutrackerUser = (m['rutracker_user'] ?? '') as String;
        rutrackerPass = (m['rutracker_pass'] ?? '') as String;
        rutrackerCookie = (m['rutracker_cookie'] ?? '') as String;
        rutrackerUa = (m['rutracker_ua'] ?? '') as String;
        torznabUrl = (m['torznab_url'] ?? '') as String;
        torznabKey = (m['torznab_key'] ?? '') as String;
        flaresolverrUrl = (m['flaresolverr_url'] ?? FlareSolverr.standaardAdres) as String;
        redactedKey = (m['redacted_key'] ?? '') as String;
        seedUren = (m['seed_uren'] as num?)?.toInt() ?? 72;
        torrentMotor = (m['torrent_motor'] ?? 'auto') as String;
        tidalClientId = (m['tidal_client_id'] ?? '') as String;
        tidalClientSecret = (m['tidal_client_secret'] ?? '') as String;
        tidalAccessToken = (m['tidal_access_token'] ?? '') as String;
        tidalRefreshToken = (m['tidal_refresh_token'] ?? '') as String;
        tidalExpiry = (m['tidal_expiry'] ?? 0) as int;
        tidalUserId = (m['tidal_user_id'] ?? '') as String;
        tidalCountry = (m['tidal_country'] ?? '') as String;
        lanEnabled = (m['lan_enabled'] ?? true) as bool;
        lanPort = (m['lan_port'] ?? 47820) as int;
        versleuteld = (m['versleuteld'] ?? true) as bool;
        deurNaarBuiten = (m['deur_naar_buiten'] ?? false) as bool;
        lanToken = (m['lan_token'] ?? '') as String;
        serverId = (m['server_id'] ?? '') as String;
        musicRoot = (m['music_root'] ?? '') as String;
        warmFacts = (m['warm_facts'] ?? true) as bool;
        stroomThuis = (m['stroom_thuis'] ?? 'max') as String;
        stroomOnderweg = (m['stroom_onderweg'] ?? 'cd') as String;
        stroomAdaptief = (m['stroom_adaptief'] ?? true) as bool;
        offlineKwaliteit = (m['offline_kwaliteit'] ?? 'cd') as String;
        nieuwOpToestel = (m['nieuw_op_toestel'] ?? Platform.isAndroid) as bool;
        nieuwOpToestelGB = ((m['nieuw_op_toestel_gb'] as num?) ?? 150).toInt().clamp(1, 4000);
        scansVooraf = (m['scans_vooraf_alle'] ?? true) as bool;
        boekjeGeluid = (m['boekje_geluid'] ?? true) as bool;
        boekjeScherp = (m['boekje_scherp'] ?? true) as bool;
        laatsteWeg = (m['laatste_weg'] ?? '') as String;
        tikKeuze = (m['tik_keuze'] ?? 'vragen') as String;
        inspraakTaal = (m['inspraak_taal'] ?? 'nl') as String;
        appVolume = ((m['app_volume'] as num?) ?? 100).toDouble().clamp(0, 100).toDouble();
        gekozenZone = (m['gekozen_zone'] ?? '') as String;
        samenVertragingMs = ((m['samen_vertraging_ms'] as num?) ?? 0).toInt().clamp(-1000, 1000);
        samenSpeakerMs = {
          for (final e in ((m['samen_speaker_ms'] as Map?) ?? const {}).entries)
            if (e.value is num) '${e.key}': (e.value as num).toInt().clamp(-2000, 2000),
        };
        radioSmaak = (m['radio_smaak'] ?? 'gemengd') as String;
        luidheid = (m['luidheid'] ?? 'normaal') as String;
        luidheidAlbum = (m['luidheid_album'] ?? true) as bool;
        luidheidUitgelegd = (m['luidheid_uitgelegd'] ?? false) as bool;
        luidheidThuisGedaan = (m['luidheid_thuis'] ?? false) as bool;
        icoonUitgelegd = (m['icoon_uitgelegd'] ?? false) as bool;
        if (m['mini_speler'] case final Map mini) miniSpeler = Map<String, Object?>.from(mini);
        vroegLuisteren = (m['vroeg_luisteren'] ?? true) as bool;
    }
  }

  /// Everything worth writing down, as it goes into the file.
  Map<String, dynamic> toJson() => {
        'discogs_token': discogsToken,
        'torbox_token': torboxToken,
        'lastfm_key': lastfmKey,
        'lastfm_user': lastfmGebruiker,
        'anthropic_key': anthropicKey,
        'anthropic_workspace': anthropicWorkspace,
        'acoustid_key': acoustidKey,
        'audiodb_key': audiodbKey,
        'soulseek_user': soulseekUser,
        'soulseek_pass': soulseekPass,
        'soulseek_port': soulseekPort,
        'rutracker_user': rutrackerUser,
        'rutracker_pass': rutrackerPass,
        'rutracker_cookie': rutrackerCookie,
        'rutracker_ua': rutrackerUa,
        'torznab_url': torznabUrl,
        'torznab_key': torznabKey,
        'flaresolverr_url': flaresolverrUrl,
        'redacted_key': redactedKey,
        'seed_uren': seedUren,
        'torrent_motor': torrentMotor,
        'tidal_client_id': tidalClientId,
        'tidal_client_secret': tidalClientSecret,
        'tidal_access_token': tidalAccessToken,
        'tidal_refresh_token': tidalRefreshToken,
        'tidal_expiry': tidalExpiry,
        'tidal_user_id': tidalUserId,
        'tidal_country': tidalCountry,
        'lan_enabled': lanEnabled,
        'lan_port': lanPort,
        'versleuteld': versleuteld,
        'deur_naar_buiten': deurNaarBuiten,
        'lan_token': lanToken,
        'server_id': serverId,
        'music_root': musicRoot,
        'warm_facts': warmFacts,
        'stroom_thuis': stroomThuis,
        'stroom_onderweg': stroomOnderweg,
        'stroom_adaptief': stroomAdaptief,
        'offline_kwaliteit': offlineKwaliteit,
        'nieuw_op_toestel': nieuwOpToestel,
        'nieuw_op_toestel_gb': nieuwOpToestelGB,
        'scans_vooraf_alle': scansVooraf,
        'boekje_geluid': boekjeGeluid,
        'boekje_scherp': boekjeScherp,
        'laatste_weg': laatsteWeg,
        'tik_keuze': tikKeuze,
        'inspraak_taal': inspraakTaal,
        'app_volume': appVolume,
        'gekozen_zone': gekozenZone,
        'samen_vertraging_ms': samenVertragingMs,
        'samen_speaker_ms': samenSpeakerMs,
        'radio_smaak': radioSmaak,
        'luidheid': luidheid,
        'luidheid_album': luidheidAlbum,
        'luidheid_uitgelegd': luidheidUitgelegd,
        'luidheid_thuis': luidheidThuisGedaan,
        'icoon_uitgelegd': icoonUitgelegd,
        'mini_speler': miniSpeler,
        'vroeg_luisteren': vroegLuisteren,
      };

  /// Write the settings down.
  ///
  /// Through a temp file and a rename, like every other state file in this app
  /// (`lan/tokens.dart`, `lan/state_store.dart`, `album_facts.dart`). It used to be a bare
  /// `writeAsString`, so a crash or a power cut mid-write truncated the one file holding the
  /// passwords — and the truncated file then read back as "everything is empty".
  Future<void> save() async {
    if (readOnly) {
      debugPrint('Refusing to save a probe AppSettings over the real one');
      return;
    }
    if (loadFailed) {
      // The file on disk is broken and we could not recover it. What is in memory is defaults, and
      // writing defaults over the only copy of the passwords is how the loss becomes permanent.
      debugPrint('Refusing to save: settings.json could not be read ($loadError)');
      return;
    }
    try {
      final f = file();
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(toJson()));
      await tmp.rename(f.path);
      // En de reservekopie meteen mee, niet pas bij de volgende start.
      //
      // **Waarom dit erbij moest.** Saber op 12-09-2026: *"zorg dat de app deze altijd onthoudt"*,
      // over de AI-sleutel. Die stond keurig in `settings.json` — 108 tekens, om 18:35 geschreven —
      // maar `settings.bak.json` was van 09:33 en wist er niets van. Alleen [load] verving de
      // reservekopie, dus tussen "jij drukt op Bewaren" en "de app start de volgende keer" bestond
      // elke net ingetypte sleutel maar op ÉÉN plek. Gaat `settings.json` in dat venster stuk of
      // weg — een opruimtool, een synchronisatiebotsing, een teruggezet profiel — dan herstelt de
      // app netjes uit een reservekopie waar jouw sleutel niet in staat, en is hij weg zonder dat
      // iets het meldt. Precies de verliesvorm waar dit hele bestand tegen verdedigt.
      //
      // Dezelfde grendel als bij [load]: een kopie die MINDER gevuld is dan de reservekopie mag hem
      // niet vervangen. Een bestand vol lege strings is geldige JSON, en zonder die grendel zou een
      // verdwaalde `AppSettings().save()` de reservekopie met blanco's overschrijven.
      try {
        final backup = backupFile();
        if (await _atLeastAsComplete(backup)) await f.copy(backup.path);
      } catch (_) {/* een reservekopie die niet te schrijven is, is geen reden om te falen */}
    } catch (e) {
      debugPrint('settings.json not written: $e');
    }
    notifyListeners();
  }
}
