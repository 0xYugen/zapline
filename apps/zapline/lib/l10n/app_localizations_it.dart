// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Italian (`it`).
class AppLocalizationsIt extends AppLocalizations {
  AppLocalizationsIt([String locale = 'it']) : super(locale);

  @override
  String get allChannels => 'Tutti i canali';

  @override
  String get favourites => 'Preferiti';

  @override
  String get recent => 'Recenti';

  @override
  String get noGroup => 'Senza gruppo';

  @override
  String get groups => 'Gruppi';

  @override
  String get allGroups => 'Tutti i gruppi';

  @override
  String get findGroup => 'Cerca un gruppo';

  @override
  String get noChannelsInGroup => 'Nessun canale in questo gruppo.';

  @override
  String get groupLocked => 'Questo gruppo è bloccato';

  @override
  String get unlockWithPin => 'Sblocca con il PIN';

  @override
  String get pressOkForPin => 'Premi OK per inserire il PIN.';

  @override
  String get enterPin => 'Inserisci il PIN';

  @override
  String get wrongPin => 'PIN errato';

  @override
  String get pinDelete => 'Cancella';

  @override
  String get cancel => 'Annulla';

  @override
  String get tvGuide => 'Guida TV';

  @override
  String get search => 'Cerca';

  @override
  String get sources => 'Sorgenti';

  @override
  String get settings => 'Impostazioni';

  @override
  String get channels => 'Canali';

  @override
  String get guide => 'Guida';

  @override
  String get liveTv => 'TV in diretta';

  @override
  String get holdOkHint =>
      'Tieni premuto OK su un canale per preferiti, nascondere e guida';

  @override
  String get noGuideInfo => 'Nessuna informazione';

  @override
  String get noGuide => 'Nessuna guida';

  @override
  String get noGuideAtTime => 'Nessuna guida per quest\'ora';

  @override
  String get earlier => 'Prima';

  @override
  String get later => 'Dopo';

  @override
  String get today => 'Oggi';

  @override
  String get yesterday => 'Ieri';

  @override
  String get tomorrow => 'Domani';

  @override
  String get now => 'Adesso';

  @override
  String tonightAt(String time) {
    return 'Stasera $time';
  }

  @override
  String get pickTime => 'Scegli un orario';

  @override
  String atTime(String time) {
    return 'Alle $time';
  }

  @override
  String thenAt(String time, String title) {
    return 'poi $time $title';
  }

  @override
  String get onNow => 'IN ONDA';

  @override
  String get replay => 'REPLAY';

  @override
  String get watchLive => 'Guarda in diretta';

  @override
  String get noGuideForChannel =>
      'Nessuna guida per questo canale.\nPuoi collegarne una da Impostazioni → Sorgenti → Correggi la guida.';

  @override
  String get inTheTvGuide => 'Nella guida TV';

  @override
  String get channelOrProgramme => 'Canale o programma';

  @override
  String get nothingFound => 'Nessun risultato.';

  @override
  String get fixTvGuide => 'Correggi la guida';

  @override
  String get fixDone => 'Fatto! Questo canale ora ha la guida.';

  @override
  String get fixAllMatched =>
      'Fatto! Ogni canale che guardi ha la guida o è segnato come senza guida.';

  @override
  String fixUnmatched(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count canali non hanno la guida.',
      one: '1 canale non ha la guida.',
    );
    return '$_temp0 Scegline uno, poi il canale della guida corrispondente.';
  }

  @override
  String get pickChannelAbove => 'Scegli un canale qui sopra.';

  @override
  String suggestionsFor(String name) {
    return 'Suggerimenti per $name';
  }

  @override
  String get guideChannels => 'Canali della guida';

  @override
  String get searchTheGuide => 'Cerca nella guida';

  @override
  String get nothingFoundTryAnother => 'Nessun risultato. Prova un altro nome.';

  @override
  String get backupTitle => 'Backup e ripristino';

  @override
  String get backupIntro =>
      'Salva sorgenti, preferiti e correzioni della guida in un file, o riportali su un nuovo dispositivo. Apri la pagina indicata qui in un browser sulla stessa rete.';

  @override
  String get backupPrivate =>
      'Il file di backup contiene le password delle sorgenti: tienilo privato.';

  @override
  String get backupOpenOnComputer =>
      'Su un computer nella stessa rete Wi-Fi, apri';

  @override
  String get backupOpenHere => 'Su questo computer, apri';

  @override
  String backupCode(String pin) {
    return 'Codice $pin';
  }

  @override
  String get noLocalNetwork =>
      'Questo dispositivo non è collegato a una rete locale.';

  @override
  String restoring(String progress) {
    return 'Ripristino… $progress';
  }

  @override
  String get pressBackWhenDone => 'Premi Indietro quando hai finito.';

  @override
  String get useYourPhone => 'Usa il telefono';

  @override
  String get backupScan => 'Inquadra per scaricare un backup o ripristinarlo.';

  @override
  String get qrLabel => 'Codice QR per aggiungere una sorgente dal telefono';

  @override
  String get orOpenOnPhone => 'Oppure apri sul telefono';

  @override
  String get code => 'Codice';

  @override
  String get addToFavourites => 'Aggiungi ai preferiti';

  @override
  String get removeFromFavourites => 'Togli dai preferiti';

  @override
  String get hideChannel => 'Nascondi questo canale';

  @override
  String get hiddenHint =>
      'Puoi mostrarlo di nuovo dai canali nascosti della sorgente';

  @override
  String get fixItsGuide => 'Correggi la sua guida';

  @override
  String get freeEpgByCountry => 'EPG gratuito per paese';

  @override
  String get freeEpgNote =>
      'Palinsesti da fonti pubbliche (iptv-epg.org, epgshare01, open-epg.com), gratuiti per uso legale. I canali vengono abbinati per nome.';

  @override
  String get findCountry => 'Cerca un paese';

  @override
  String minutesLeft(int minutes) {
    return 'mancano $minutes min';
  }

  @override
  String hoursMinutesLeft(int hours, int minutes) {
    return 'mancano $hours h $minutes min';
  }

  @override
  String get language => 'Lingua';

  @override
  String get languageDevice => 'Come il dispositivo';

  @override
  String get watch => 'Guarda';

  @override
  String get fromTheStart => 'Dall\'inizio';

  @override
  String get replayAction => 'Rivedi';

  @override
  String get remindMe => 'Ricordamelo';

  @override
  String get reminderSet => 'Promemoria attivo';

  @override
  String get watchChannel => 'Guarda il canale';

  @override
  String nextAt(String time, String title) {
    return 'Dopo: $time $title';
  }

  @override
  String get continueWatching => 'Continua a guardare';

  @override
  String get favouritesEmpty =>
      'Ancora nessun preferito.\nTieni premuto un canale e scegli “Aggiungi ai preferiti”.';

  @override
  String reminderNow(String title, String channel) {
    return '$title sta per iniziare su $channel';
  }

  @override
  String get searchTooltip => 'Cerca canali e programmi';

  @override
  String get lessThanAMinute => 'Sta finendo';

  @override
  String get back => 'Indietro';

  @override
  String get previousChannel => 'Canale precedente';

  @override
  String get nextChannel => 'Canale successivo';

  @override
  String get backToLive => 'Torna alla diretta';

  @override
  String get watchFromStart => 'Guarda dall\'inizio';

  @override
  String get startShort => 'INIZIO';

  @override
  String get liveShort => 'DIRETTA';

  @override
  String get liveBadge => 'LIVE';

  @override
  String get onAirNow => 'In onda';

  @override
  String get catchUpBadge => 'REPLAY';

  @override
  String get pictureSize => 'Immagine: adatta, zoom, estendi';

  @override
  String get channelList => 'Canali';

  @override
  String get programmeInfo => 'Info programma';

  @override
  String get audioAndSubtitles => 'Audio e sottotitoli';

  @override
  String get audio => 'Audio';

  @override
  String get subtitles => 'Sottotitoli';

  @override
  String get subtitlesOff => 'Disattivati';

  @override
  String trackNumber(int n) {
    return 'Traccia $n';
  }

  @override
  String get noOtherTracks => 'Questo canale ha una sola traccia audio.';

  @override
  String get swipeHint =>
      'Scorri al centro per cambiare canale; ai lati, luminosità e volume';

  @override
  String get noArchive => 'Nessun archivio per questo programma';

  @override
  String get channelUnavailable => 'Questo canale ora non è disponibile';

  @override
  String get archiveUnavailable =>
      'Questo programma non è disponibile nell\'archivio';

  @override
  String get tryAnotherChannelKeys =>
      'Premi Su o Giù per provare un altro canale.';

  @override
  String get tryAnotherChannelTouch =>
      'Scorri su o giù per provare un altro canale.';

  @override
  String get pressRightForLive => 'Premi Destra per tornare alla diretta.';

  @override
  String catchUpLine(String title) {
    return 'Replay: $title';
  }

  @override
  String nowLine(String title) {
    return 'Ora: $title';
  }

  @override
  String get prevChannelKey => 'Canale precedente (Pag Su)';

  @override
  String get nextChannelKey => 'Canale successivo (Pag Giù)';

  @override
  String get channelListKey => 'Lista canali (Invio)';

  @override
  String get tuning => 'sintonizzazione…';

  @override
  String zapTime(int ms) {
    return 'zap $ms ms';
  }

  @override
  String get refreshing => 'Aggiornamento…';

  @override
  String get refreshed => 'Aggiornato.';

  @override
  String refreshFailed(String error) {
    return 'Aggiornamento non riuscito: $error';
  }

  @override
  String get enterFullLink => 'Inserisci un link completo, che inizi con http.';

  @override
  String get guideAdded => 'Guida aggiunta. Aggiorna per caricarla.';

  @override
  String loadingFreeEpg(String country) {
    return 'Caricamento dell\'EPG gratuito per $country…';
  }

  @override
  String freeEpgAdded(String country, int matched, int total) {
    return 'EPG $country aggiunto: guida TV per $matched canali su $total.';
  }

  @override
  String get shiftSaved => 'Spostamento salvato. Aggiorna per applicarlo.';

  @override
  String get noGroupChannels => 'Canali senza gruppo';

  @override
  String get setPinFirst =>
      'Imposta un PIN nelle Impostazioni prima di bloccare i gruppi.';

  @override
  String get unlockGroup => 'Sblocca (senza PIN)';

  @override
  String get lockWithPin => 'Blocca con il PIN';

  @override
  String get followFilterAgain => 'Torna a seguire il filtro';

  @override
  String get sectionGuide => 'Guida TV (EPG)';

  @override
  String get sectionGroups => 'Gruppi e filtri';

  @override
  String get sectionHidden => 'Canali nascosti';

  @override
  String get sectionName => 'Nome e accesso';

  @override
  String get name => 'Nome';

  @override
  String get nameSaved => 'Nome salvato.';

  @override
  String get save => 'Salva';

  @override
  String get server => 'Server';

  @override
  String get username => 'Nome utente';

  @override
  String get tvGuidesEpg => 'Guide TV (EPG)';

  @override
  String get epgIntro =>
      'L\'EPG della sorgente si carica da solo. Qui puoi aggiungere altri link EPG (XMLTV); per ogni canale vince il primo che lo contiene.';

  @override
  String get addFreeEpgByCountry => 'Aggiungi un EPG gratuito per paese';

  @override
  String freeEpgEntry(String country, String host) {
    return 'EPG gratuito · $country ($host)';
  }

  @override
  String get guideRemoved => 'Guida rimossa.';

  @override
  String get remove => 'Rimuovi';

  @override
  String get addEpgLink => 'Aggiungi un link EPG (XMLTV, .xml o .xml.gz)';

  @override
  String get add => 'Aggiungi';

  @override
  String get guideTimeShift => 'Spostamento orario della guida';

  @override
  String get guideTimeShiftHint => 'Per le guide con gli orari sbagliati.';

  @override
  String get refreshNow => 'Aggiorna ora';

  @override
  String get showTheseGroups => 'Mostra questi gruppi';

  @override
  String get filterHelp =>
      'Parole separate da virgole. IT trova \"IT | Sport\" ma non \"Hits\"; ital* trova Italia e Italy; IT| trova esattamente quel testo. Nascondere vince sempre.';

  @override
  String get presetItalian => 'Solo italiani';

  @override
  String get presetAdult => 'Nascondi adulti';

  @override
  String get presetVod => 'Nascondi film e serie';

  @override
  String get clear => 'Svuota';

  @override
  String get showOnlyGroupsWith => 'Mostra solo i gruppi con (vuoto = tutti)';

  @override
  String get hideGroupsWith => 'Nascondi i gruppi con';

  @override
  String filterPreview(int groups, int all, int channels) {
    return 'Mostra $groups gruppi su $all · $channels canali';
  }

  @override
  String get filterApplied => 'Filtro applicato.';

  @override
  String get applyFilter => 'Applica il filtro';

  @override
  String get applied => 'Applicato';

  @override
  String get groupsHelp =>
      'Tocca per mostrare o nascondere un gruppo. Tieni premuto per bloccarlo con il PIN o farlo tornare a seguire il filtro.';

  @override
  String groupState(int count, String state, String by) {
    String _temp0 = intl.Intl.selectLogic(state, {
      'hidden': 'nascosto',
      'other': 'visibile',
    });
    String _temp1 = intl.Intl.selectLogic(by, {
      'filter': ' dal filtro',
      'other': '',
    });
    return '$count · $_temp0$_temp1';
  }

  @override
  String get noHiddenChannels =>
      'Nessun canale nascosto. Tieni premuto un canale e scegli “Nascondi questo canale”.';

  @override
  String get showAgain => 'Mostra di nuovo';

  @override
  String refreshResult(int channels, int programmes) {
    return '$channels canali, $programmes programmi in guida';
  }

  @override
  String refreshGuideFailed(String errors) {
    return 'Canali aggiornati, guida non riuscita ($errors)';
  }

  @override
  String removeSourceTitle(String name) {
    return 'Rimuovere $name?';
  }

  @override
  String get removeSourceMessage =>
      'Spariscono anche i suoi canali, preferiti e abbinamenti della guida. Potrai riaggiungerla in seguito.';

  @override
  String get removeSource => 'Rimuovi questa sorgente';

  @override
  String channelsWithoutGuide(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count canali non hanno ancora la guida TV.',
      one: '1 canale non ha ancora la guida TV.',
    );
    return '$_temp0';
  }

  @override
  String addFreeEpgFor(String country) {
    return 'Aggiungi l\'EPG gratuito per $country';
  }

  @override
  String get addFreeEpg => 'Aggiungi un EPG gratuito';

  @override
  String get matchThem => 'Abbinali';

  @override
  String get guideFromSource => 'Dalla sorgente';

  @override
  String freeEpgShort(String countries) {
    return 'EPG gratuito $countries';
  }

  @override
  String extraGuides(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count guide in più',
      one: '1 guida in più',
    );
    return '$_temp0';
  }

  @override
  String shiftedBy(String value) {
    return 'spostata $value';
  }

  @override
  String get filterOn => 'Filtro attivo';

  @override
  String groupsShown(int shown, int all) {
    return '$shown gruppi visibili su $all';
  }

  @override
  String hiddenCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count nascosti',
      one: '1 nascosto',
      zero: 'Nessuno',
    );
    return '$_temp0';
  }

  @override
  String syncingProgress(String progress) {
    return 'Aggiornamento… $progress';
  }

  @override
  String epgFailed(String errors) {
    return 'Impossibile caricare l\'EPG: $errors';
  }

  @override
  String get epgEmptyPerChannel =>
      'La sorgente ha mandato un EPG vuoto; cosa c\'è in onda viene chiesto canale per canale.';

  @override
  String get epgEmpty =>
      'La sorgente ha mandato un EPG vuoto. Aggiungi un EPG gratuito o un link.';

  @override
  String updatedAt(String day, String time) {
    return 'Aggiornata $day alle $time';
  }

  @override
  String get neverSynced => 'Mai aggiornata';

  @override
  String channelCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count canali',
      one: '1 canale',
    );
    return '$_temp0';
  }

  @override
  String guideFor(int count) {
    return 'Guida TV per $count';
  }

  @override
  String guidePercent(int percent) {
    return 'guida $percent%';
  }

  @override
  String get addSource => 'Aggiungi una sorgente';

  @override
  String get watching => 'Visione';

  @override
  String get openLastChannel => 'Apri l\'ultimo canale all\'avvio';

  @override
  String get openLastChannelHint => 'Come accendere la TV.';

  @override
  String get pictureSizeSetting => 'Formato immagine';

  @override
  String get fitFit => 'Adatta';

  @override
  String get fitZoom => 'Zoom';

  @override
  String get fitStretch => 'Estendi';

  @override
  String get channelNumbers => 'Numeri dei canali';

  @override
  String get numbersProvider => 'Del provider';

  @override
  String get numbersSequential => '1, 2, 3…';

  @override
  String get clock24h => 'Orologio a 24 ore';

  @override
  String get daysToKeep => 'Giorni di guida';

  @override
  String get daysToKeepHint => 'Meno giorni, aggiornamenti più veloci.';

  @override
  String daysCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count giorni',
      one: '1 giorno',
    );
    return '$_temp0';
  }

  @override
  String get updateAutomatically => 'Aggiorna le sorgenti in automatico';

  @override
  String get refreshNever => 'Mai';

  @override
  String everyHours(int hours) {
    return 'Ogni $hours h';
  }

  @override
  String get privacyAndSafety => 'Privacy e sicurezza';

  @override
  String get parentalPin => 'PIN parentale';

  @override
  String get parentalPinHint => 'I gruppi bloccati chiedono il PIN.';

  @override
  String get on => 'Attivo';

  @override
  String get off => 'Disattivo';

  @override
  String get about => 'Informazioni';

  @override
  String get aboutLine =>
      'Libero e open source · Nessun canale incluso · Licenze';

  @override
  String get choosePin => 'Scegli un PIN di 4 cifre';

  @override
  String get enterItAgain => 'Inseriscilo di nuovo';

  @override
  String get pinsDiffer => 'I due PIN sono diversi. Nessuna modifica.';

  @override
  String get pinSaved =>
      'PIN salvato. Blocca i gruppi da Gruppi e filtri della sorgente.';

  @override
  String get enterCurrentPin => 'Inserisci il PIN attuale';

  @override
  String get pinRemoved => 'PIN rimosso e tutti i gruppi sbloccati.';

  @override
  String get changePin => 'Cambia PIN';

  @override
  String get removePin => 'Rimuovi PIN';

  @override
  String get lockNow => 'Blocca ora';

  @override
  String get lockedAgain => 'Gruppi bloccati di nuovo nascosti.';

  @override
  String get tagline =>
      'I tuoi canali, la tua guida TV. Gratis, senza account, senza pubblicità.';

  @override
  String get howDoYouGetChannels => 'Come ricevi i tuoi canali?';

  @override
  String get xtreamChoice => 'Accesso al server (Xtream)';

  @override
  String get xtreamChoiceHint => 'Indirizzo del server, nome utente e password';

  @override
  String get m3uChoice => 'Link della playlist (M3U)';

  @override
  String get m3uChoiceHint => 'Un link che finisce in .m3u o .m3u8';

  @override
  String get restoreChoice => 'Ripristina un backup';

  @override
  String get restoreChoiceHint =>
      'Porta sorgenti e preferiti da un altro dispositivo';

  @override
  String get noChannelsIncluded =>
      'Zapline non include canali né playlist. Riproduce solo le sorgenti che aggiungi.';

  @override
  String get errorDuplicate => 'Questa sorgente è già stata aggiunta.';

  @override
  String get errorUnreachable =>
      'Impossibile raggiungere il server. Controlla l\'indirizzo e la connessione a internet.';

  @override
  String get errorLogin =>
      'Il server ha rifiutato l\'accesso. Controlla nome utente e password.';

  @override
  String get errorNotFound =>
      'Nessun contenuto a quell\'indirizzo. Controlla il link.';

  @override
  String errorGeneric(String error) {
    return 'Connessione non riuscita: $error';
  }

  @override
  String get pairingHint =>
      'Con la fotocamera del telefono inserisci i dati della lista; con Zapline sul telefono (Invia a un altro dispositivo) copi tutta la configurazione.';

  @override
  String get paste => 'Incolla';

  @override
  String get addFirstSource => 'Aggiungi la tua prima sorgente';

  @override
  String get xtreamFormHint =>
      'Incolla il link che ti ha mandato il provider: se contiene nome utente e password, li compiliamo noi.';

  @override
  String get m3uFormHint =>
      'Incolla il link della playlist. Se il provider ti ha dato anche un link della guida TV (EPG), aggiungilo sotto.';

  @override
  String get addSourceHint =>
      'Incolla il link di una playlist o l\'indirizzo del server. I link Xtream vengono riconosciuti da soli e la guida TV si imposta in automatico.';

  @override
  String get serverAddress => 'Indirizzo del server';

  @override
  String get playlistLink => 'Link della playlist';

  @override
  String get urlOrServer => 'Link della playlist o indirizzo del server';

  @override
  String xtreamDetected(String user, String host) {
    return 'Accesso Xtream riconosciuto: $user @ $host';
  }

  @override
  String get epgLinkOptional => 'Link della guida TV (EPG), facoltativo';

  @override
  String get storedOnDevice =>
      'Salvati solo su questo dispositivo, nell\'archivio sicuro del sistema.';

  @override
  String get connect => 'Collegati';

  @override
  String get restoreFromBackup => 'Ripristina da un backup';

  @override
  String get usernameXtreamOnly => 'Nome utente (solo Xtream)';

  @override
  String get password => 'Password';

  @override
  String get passwordXtreamOnly => 'Password (solo Xtream)';

  @override
  String get hidePassword => 'Nascondi password';

  @override
  String get showPassword => 'Mostra password';

  @override
  String get connecting => 'Connessione…';

  @override
  String get stepLogin => 'Accesso';

  @override
  String get stepChannels => 'Canali';

  @override
  String stepChannelsCount(int count) {
    return '$count canali';
  }

  @override
  String get stepGuide => 'Guida TV';

  @override
  String stepGuideCount(int count) {
    return 'Guida $count';
  }

  @override
  String get stepMatching => 'Abbinamento';

  @override
  String get epgOfferTitle => 'Vuoi una guida TV più completa?';

  @override
  String epgOfferMessage(int count, String country) {
    return '$count canali di questa sorgente non hanno la guida TV. Un EPG pubblico gratuito per $country può coprirne la maggior parte.';
  }

  @override
  String get notNow => 'Non ora';

  @override
  String get tv => 'TV';

  @override
  String get movies => 'Film';

  @override
  String get series => 'Serie';

  @override
  String get myList => 'La mia lista';

  @override
  String get addToMyList => 'La mia lista';

  @override
  String get inMyList => 'Nella lista';

  @override
  String get addedToMyList => 'Aggiunto alla tua lista';

  @override
  String get removedFromMyList => 'Tolto dalla tua lista';

  @override
  String get recentlyAdded => 'Aggiunti di recente';

  @override
  String get seeAll => 'Vedi tutti';

  @override
  String get allTitles => 'Tutti';

  @override
  String get categories => 'Categorie';

  @override
  String get noTitles => 'Nessun titolo qui.';

  @override
  String get myListEmpty =>
      'Aggiungi film e serie alla tua lista per ritrovarli qui.';

  @override
  String get play => 'Riproduci';

  @override
  String get resume => 'Riprendi';

  @override
  String get startOver => 'Ricomincia';

  @override
  String get trailer => 'Trailer';

  @override
  String get moreLikeThis => 'Titoli simili';

  @override
  String get director => 'Regia';

  @override
  String get cast => 'Cast';

  @override
  String seasonNumber(int number) {
    return 'Stagione $number';
  }

  @override
  String episodeCode(int season, int episode) {
    return 'S$season·E$episode';
  }

  @override
  String playEpisode(int season, int episode) {
    return 'Riproduci S$season·E$episode';
  }

  @override
  String continueEpisode(int season, int episode) {
    return 'Continua S$season·E$episode';
  }

  @override
  String episodeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count episodi',
      one: '1 episodio',
    );
    return '$_temp0';
  }

  @override
  String titleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titoli',
      one: '1 titolo',
    );
    return '$_temp0';
  }

  @override
  String get noEpisodes => 'Nessun episodio disponibile.';

  @override
  String get detailsUnavailable =>
      'Impossibile caricare i dettagli. Controlla la connessione e riprova.';

  @override
  String get retry => 'Riprova';

  @override
  String get nextEpisode => 'Prossimo episodio';

  @override
  String nextEpisodeIn(int seconds) {
    return 'Prossimo episodio tra $seconds s';
  }

  @override
  String get rewind10 => 'Indietro 10 secondi';

  @override
  String get forward10 => 'Avanti 10 secondi';

  @override
  String get pause => 'Pausa';

  @override
  String hoursMinutes(int hours, int minutes) {
    return '$hours h $minutes min';
  }

  @override
  String minutesShort(int minutes) {
    return '$minutes min';
  }

  @override
  String get videoUnavailable => 'Questo titolo non si può riprodurre ora.';

  @override
  String get searchMoviesSeries => 'Film e serie';

  @override
  String get searchTooltipVod => 'Cerca canali, programmi, film e serie';

  @override
  String seasonCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count stagioni',
      one: '1 stagione',
    );
    return '$_temp0';
  }

  @override
  String filterPreviewVod(int shown, int all, int titles) {
    return '$shown categorie su $all visibili · $titles titoli';
  }

  @override
  String get applyFilterEverywhere => 'Applica a TV, film e serie';

  @override
  String get filterAppliedEverywhere => 'Filtro applicato a TV, film e serie';

  @override
  String get channelProgrammeOrTitle => 'Canale, programma, film o serie';

  @override
  String get channelVersion => 'Versione (4K, HD…)';

  @override
  String get versionUhd => 'Ultra HD';

  @override
  String get versionFhd => 'Full HD';

  @override
  String get versionHd => 'HD';

  @override
  String get versionSd => 'SD';

  @override
  String get versionOther => 'Altra versione';

  @override
  String versionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count versioni dalla tua lista',
      one: '1 versione',
    );
    return '$_temp0';
  }

  @override
  String versionPlaying(String quality) {
    return 'Versione: $quality';
  }

  @override
  String get rememberVersion => 'Ricorda per questo canale';

  @override
  String get rememberVersionHintBest => 'Altrimenti parte la qualità migliore';

  @override
  String get rememberVersionHintSaver => 'Altrimenti parte la versione HD';

  @override
  String get mergeVersions => 'Unisci HD, Full HD e 4K';

  @override
  String get mergeVersionsHint =>
      'Una riga per canale; tienila premuta per scegliere la versione';

  @override
  String get preferredQuality => 'Qualità da riprodurre';

  @override
  String get qualityBest => 'La migliore';

  @override
  String get qualitySaver => 'Risparmio dati (HD)';

  @override
  String get filterSaved => 'Salvato';

  @override
  String get undo => 'Annulla';

  @override
  String get whatToSee => 'Cosa vuoi vedere?';

  @override
  String get italianOnlyTv => 'Solo canali italiani';

  @override
  String get italianOnlyMovies => 'Solo film italiani';

  @override
  String get italianOnlyShows => 'Solo serie italiane';

  @override
  String get everything => 'Tutto';

  @override
  String get pickByHand => 'Scelgo io paesi e gruppi';

  @override
  String get pickByHandHint => 'Accendi e spegni qui sotto';

  @override
  String get keywordFilterOn => 'Filtro con parole chiave attivo (Avanzate)';

  @override
  String tallyTv(int groups, int items) {
    String _temp0 = intl.Intl.pluralLogic(
      groups,
      locale: localeName,
      other: '$groups gruppi',
      one: '1 gruppo',
    );
    return '$_temp0 · $items canali';
  }

  @override
  String tallyMovies(int groups, int items) {
    String _temp0 = intl.Intl.pluralLogic(
      groups,
      locale: localeName,
      other: '$groups categorie',
      one: '1 categoria',
    );
    return '$_temp0 · $items film';
  }

  @override
  String tallyShows(int groups, int items) {
    String _temp0 = intl.Intl.pluralLogic(
      groups,
      locale: localeName,
      other: '$groups categorie',
      one: '1 categoria',
    );
    return '$_temp0 · $items serie';
  }

  @override
  String youWillSeeTv(int groups, int items) {
    String _temp0 = intl.Intl.pluralLogic(
      groups,
      locale: localeName,
      other: '$groups gruppi',
      one: '1 gruppo',
    );
    return 'Vedrai $items canali in $_temp0';
  }

  @override
  String youWillSeeMovies(int groups, int items) {
    String _temp0 = intl.Intl.pluralLogic(
      groups,
      locale: localeName,
      other: '$groups categorie',
      one: '1 categoria',
    );
    return 'Vedrai $items film in $_temp0';
  }

  @override
  String youWillSeeShows(int groups, int items) {
    String _temp0 = intl.Intl.pluralLogic(
      groups,
      locale: localeName,
      other: '$groups categorie',
      one: '1 categoria',
    );
    return 'Vedrai $items serie in $_temp0';
  }

  @override
  String get hideAdult => 'Nascondi contenuti per adulti';

  @override
  String hiddenNumber(int count) {
    return '$count nascosti';
  }

  @override
  String get byCountry => 'Per paese';

  @override
  String get otherGroups => 'Altri gruppi';

  @override
  String allHidden(int total) {
    return 'Nascosti · $total';
  }

  @override
  String shownOf(int shown, int total) {
    return '$shown di $total visibili';
  }

  @override
  String get advancedKeywords => 'Avanzate: filtro con parole chiave';

  @override
  String allGroupsOf(String name) {
    return 'Tutto $name';
  }

  @override
  String get allShown => 'Tutti visibili';

  @override
  String get allHiddenDone => 'Tutti nascosti';

  @override
  String get groupSwitchHint =>
      'L\'interruttore mostra o nasconde un gruppo. Il lucchetto chiede il PIN per aprirlo.';

  @override
  String get categorySwitchHint =>
      'L\'interruttore mostra o nasconde una categoria.';

  @override
  String get asksForPin => 'chiede il PIN';

  @override
  String groupShownMsg(String name) {
    return '$name visibile';
  }

  @override
  String groupHiddenMsg(String name) {
    return '$name nascosto';
  }

  @override
  String guideCoverage(int matched, int total) {
    return '$matched canali su $total hanno la guida';
  }

  @override
  String guideFailedLine(String error) {
    return 'Una guida non si è caricata: $error';
  }

  @override
  String get matchOneByOne => 'Scegli tu la guida giusta, uno alla volta';

  @override
  String get guidesInUse => 'Guide in uso';

  @override
  String get providerGuide => 'Del tuo provider';

  @override
  String get providerGuideHint => 'Sempre attiva';

  @override
  String get providerGuidePerChannel =>
      'Sempre attiva · chiesta anche canale per canale';

  @override
  String freeGuideOf(String country) {
    return 'Gratis · $country';
  }

  @override
  String get freeGuideHint => 'Guida pubblica, completa quella del provider';

  @override
  String get guideLink => 'Un tuo link (XMLTV)';

  @override
  String guideRemovedNamed(String name) {
    return '$name tolta';
  }

  @override
  String get addGuide => 'Aggiungi una guida';

  @override
  String get addFreeGuide => 'Guida gratis per paese (consigliata)';

  @override
  String get addGuideLink => 'Un mio link (XMLTV)';

  @override
  String get ifSomethingsOff => 'Se qualcosa non torna';

  @override
  String get timesWrong => 'Gli orari sono sbagliati';

  @override
  String get timesWrongHint => 'Sposta avanti o indietro una guida o tutte';

  @override
  String get whichGuideToShift => 'Quale guida vuoi spostare?';

  @override
  String get allGuides => 'Tutte le guide';

  @override
  String get shiftTimes => 'Sposta orario';

  @override
  String get shiftBy => 'Sposta di…';

  @override
  String get noShift => 'Nessuno spostamento';

  @override
  String get refreshGuideNow => 'Aggiorna la guida adesso';

  @override
  String get refreshGuideHint => 'Si aggiorna anche da sola';

  @override
  String matchProgress(int current, int total) {
    return 'Canale $current di $total senza guida';
  }

  @override
  String sureMatches(int count) {
    return '$count abbinamenti quasi certi';
  }

  @override
  String get sureMatchesHint => 'Stesso nome, cambia solo HD o FHD';

  @override
  String sureMatchesTaken(int count) {
    return '$count canali ora hanno la guida';
  }

  @override
  String get takeAll => 'Applica';

  @override
  String inGroupNoGuide(String group) {
    return '$group · senza guida';
  }

  @override
  String get whichGuide =>
      'Quale di queste guide è giusta? Riconoscila da cosa trasmette adesso:';

  @override
  String get noSuggestions =>
      'Nessuna guida somiglia a questo canale. Cercala per nome:';

  @override
  String get veryLikely => 'MOLTO PROBABILE';

  @override
  String airingNow(String title, String time) {
    return 'Ora: $title · fino alle $time';
  }

  @override
  String get nothingAiringNow => 'Nessun programma adesso';

  @override
  String get searchAnotherGuide => 'Non c\'è? Cerca un\'altra guida';

  @override
  String get noGuideForIt => 'Senza guida';

  @override
  String get skipForNow => 'Salta per ora';

  @override
  String guideLinked(String channel, String guide) {
    return '$channel ora usa la guida di $guide';
  }

  @override
  String get versionUhdHint => 'Serve una connessione veloce';

  @override
  String get versionFhdHint => 'Immagine nitida, va bene quasi sempre';

  @override
  String get versionHdHint => 'Consuma meno dati';

  @override
  String get versionSdHint => 'Consumo minimo';

  @override
  String get keepScreenOn => 'Schermo sempre acceso';

  @override
  String get keepScreenOnHint => 'Finché Zapline è aperta';

  @override
  String get otherDevices => 'Altri dispositivi';

  @override
  String get receiveTitle => 'Ricevi da un altro dispositivo';

  @override
  String get receiveHint =>
      'Sorgenti, filtri, preferiti e impostazioni dal telefono';

  @override
  String get sendTitle => 'Invia a un altro dispositivo';

  @override
  String get sendHint =>
      'Tutta la configurazione a una TV o un PC, inquadrando il codice';

  @override
  String get receiveIntro =>
      'Porta qui sorgenti, filtri, preferiti, la tua lista e le impostazioni del telefono. Niente da scrivere col telecomando.';

  @override
  String get receiveStep1 => 'Apri Zapline sul telefono';

  @override
  String get receiveStep2 => 'Impostazioni → Invia a un altro dispositivo';

  @override
  String get receiveStep3 => 'Inquadra questo codice';

  @override
  String get scanWithZapline => 'Inquadra con Zapline';

  @override
  String get sameWifi => 'Tutti e due sulla stessa rete Wi-Fi.';

  @override
  String get receivedTitle => 'Ricevuto';

  @override
  String get downloadingChannels => 'Scarico canali e guida…';

  @override
  String get startWatching => 'Inizia a guardare';

  @override
  String get deviceNotFound =>
      'Non riesco a raggiungere la TV. Controlla che telefono e TV siano sulla stessa rete di casa e che sul telefono non sia attiva una VPN, poi riprova.';

  @override
  String get notAZaplineCode => 'Questo non è un codice di Zapline.';

  @override
  String get typeCode => 'Scrivi il codice a mano';

  @override
  String get deviceAddress => 'Indirizzo mostrato sulla TV';

  @override
  String get sendFailed => 'L\'invio non è riuscito. Riprova.';

  @override
  String sendTo(String name) {
    return 'Invia a $name';
  }

  @override
  String get scanTheCode => 'Inquadra il codice sulla TV o sul PC';

  @override
  String get scanTheCodeHint =>
      'Su TV o PC apri Zapline → Ricevi da un altro dispositivo. Stessa rete Wi-Fi.';

  @override
  String get connectedTo => 'Collegato. I dati restano dentro la rete di casa.';

  @override
  String get sendSources => 'Sorgenti e password';

  @override
  String sourcesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count liste',
      one: '1 lista',
    );
    return '$_temp0';
  }

  @override
  String get sendFilters => 'Filtri, gruppi e canali nascosti';

  @override
  String get sendFiltersHint => 'Cosa mostra ogni lista';

  @override
  String get sendFavouritesHint => 'I tuoi canali preferiti';

  @override
  String get sendGuideHint => 'Guide aggiunte e canali abbinati a mano';

  @override
  String get sendWatching => 'La mia lista e titoli iniziati';

  @override
  String get sendWatchingHint => 'Riprendi da dove eri rimasto';

  @override
  String get sendSettings => 'Impostazioni dell\'app';

  @override
  String get sendSettingsHint => 'Lingua, qualità, numeri dei canali…';

  @override
  String get sendPinHint => 'Spento: lì potrai sceglierne un altro';

  @override
  String get sendReplaces =>
      'Quello che c\'è già sull\'altro dispositivo viene sostituito.';

  @override
  String get send => 'Invia';

  @override
  String get sentTitle => 'Inviato';

  @override
  String sentHint(String name) {
    return '$name sta scaricando i canali adesso.';
  }

  @override
  String get done => 'Fatto';

  @override
  String get castButton => 'Trasmetti alla TV';

  @override
  String castTo(String title) {
    return 'Trasmetti $title a…';
  }

  @override
  String get castSearching => 'Cerco Zapline sulla rete di casa…';

  @override
  String get castNoneFound =>
      'Nessuno Zapline trovato. Apri Zapline sulla TV o sul PC, sulla stessa rete Wi-Fi.';

  @override
  String get castZaplineDevice => 'Zapline';

  @override
  String get castOneStream =>
      'Il telefono smette di riprodurre e diventa il telecomando: resta una connessione sola.';

  @override
  String castNoList(String device) {
    return '$device non ha questa lista. Inviagliela da Impostazioni → Invia a un altro dispositivo.';
  }

  @override
  String castUnreachable(String device) {
    return 'Non raggiungo $device.';
  }

  @override
  String castFailed(String device) {
    return '$device non è riuscito a riprodurlo.';
  }

  @override
  String castOnAir(String device) {
    return 'In onda su $device';
  }

  @override
  String get castLost => 'Contatto perso con la TV';

  @override
  String get castStopped => 'Fermato';

  @override
  String get castWatchHere => 'Guarda qui';

  @override
  String get castStop => 'Ferma sulla TV';

  @override
  String pinWait(int seconds) {
    return 'Troppi PIN sbagliati. Riprova tra $seconds s.';
  }

  @override
  String castLocked(String device) {
    return 'Quel canale è bloccato col PIN su $device.';
  }

  @override
  String get castCodeExpired => 'Il codice è scaduto. Chiudi e riprova.';

  @override
  String castPairTitle(String device) {
    return 'Abbina $device';
  }

  @override
  String castPairHint(String device) {
    return 'Scrivi il codice che compare adesso su $device. Si fa una volta sola.';
  }

  @override
  String get castPairing => 'Abbina un telefono';

  @override
  String castPairingAsk(String phone) {
    return '$phone vuole mandare quello che guarda su questo schermo. Scrivi questo codice sul telefono:';
  }

  @override
  String get castAPhone => 'Un telefono';

  @override
  String get castPairedPhones => 'Telefoni abbinati';

  @override
  String castPairedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count telefoni possono trasmettere qui',
      one: '1 telefono può trasmettere qui',
    );
    return '$_temp0';
  }

  @override
  String get castUnpairAll => 'Scollega tutti';

  @override
  String get castUnpaired => 'Telefoni scollegati';

  @override
  String get noKeystoreTitle => 'Password salvate solo in Zapline';

  @override
  String get noKeystoreHint =>
      'Questo sistema non ha un portachiavi funzionante: le password delle sorgenti restano nei dati di Zapline su questo dispositivo.';

  @override
  String get updateGroup => 'Aggiornamento';

  @override
  String updateAvailable(String version) {
    return 'Nuova versione $version';
  }

  @override
  String get updateHint => 'Tocca per scaricarla e installarla';

  @override
  String get updateHintDesktop => 'Apre la pagina per scaricarla';

  @override
  String get updateNow => 'Aggiorna';

  @override
  String updateDownloading(int percent) {
    return 'Download… $percent%';
  }

  @override
  String get updateAllowInstall =>
      'Consenti a Zapline di installare app: l\'aggiornamento riparte appena torni';

  @override
  String updateFailed(String error) {
    return 'Aggiornamento non riuscito: $error';
  }

  @override
  String get updateHintReady => 'Già scaricata: tocca per installarla';

  @override
  String get updateInstall => 'Installa';

  @override
  String updateReadyAnnounce(String version) {
    return 'Zapline $version è pronta da installare';
  }

  @override
  String get updateInstalling =>
      'Installazione in corso: Zapline si chiude, poi riaprila';

  @override
  String get updateAnnounce => 'È uscita una nuova versione di Zapline';

  @override
  String get checkUpdates => 'Controlla aggiornamenti';

  @override
  String get checkUpdatesHint =>
      'All’apertura e ogni tanto chiede a GitHub l’ultima versione. Non invia nulla su di te';

  @override
  String get checkUpdatesNow => 'Controlla adesso';

  @override
  String get checkingUpdates => 'Controllo…';

  @override
  String get upToDate => 'Zapline è aggiornata';

  @override
  String get updateCheckFailed => 'GitHub non risponde, riprova più tardi';

  @override
  String get sendTimedOut =>
      'La TV non ha risposto in tempo. Tieni aperta su “Ricevi” e riprova: quello che è già arrivato resta.';

  @override
  String get loadingYourList => 'Sto caricando la tua lista';

  @override
  String get loadingYourListHint =>
      'Canali, film e guida arrivano tra poco: puoi aspettare qui.';

  @override
  String get updatingList => 'Aggiorno la lista…';

  @override
  String get setupReceived => 'Configurazione ricevuta dal telefono';

  @override
  String get searchMovies => 'Cerca un film';

  @override
  String get searchShows => 'Cerca una serie';

  @override
  String get playerOptions => 'Opzioni';

  @override
  String get holdOkForOptions => 'Tieni premuto OK per le opzioni';

  @override
  String reconnecting(int attempt, int total) {
    return 'Riconnessione… ($attempt di $total)';
  }

  @override
  String get streamTimeout => 'Il canale non è partito in tempo';

  @override
  String get pressOkToRetry =>
      'Premi OK per riprovare, o Su e Giù per un altro canale';

  @override
  String backToChannel(String channel) {
    return 'Torna a $channel';
  }

  @override
  String noChannelNumber(int number) {
    return 'Nessun canale $number';
  }

  @override
  String pictureSizeIs(String fit) {
    return 'Immagine: $fit';
  }

  @override
  String get loadingChannel => 'Caricamento del canale';

  @override
  String lastUpdateFailed(String reason) {
    return 'Ultimo aggiornamento non riuscito: $reason';
  }

  @override
  String get dismiss => 'Chiudi';

  @override
  String pairingDone(int count) {
    return 'Fatto! $count canali aggiunti.';
  }

  @override
  String pairingDoneWithGuide(int count) {
    return 'Fatto! $count canali aggiunti con la guida TV.';
  }

  @override
  String pairingFailed(String reason) {
    return 'La TV non è riuscita a collegarsi: $reason';
  }

  @override
  String get pairingBusy =>
      'La TV sta caricando un\'altra sorgente. Riprova tra un momento.';

  @override
  String channelHiddenNamed(String name) {
    return '$name è nascosto';
  }

  @override
  String sourceUpdateFailedNamed(String name) {
    return 'Impossibile aggiornare $name';
  }

  @override
  String restoreSummary(int added, int updated) {
    String _temp0 = intl.Intl.pluralLogic(
      added,
      locale: localeName,
      other: '$added sorgenti ripristinate',
      one: '1 sorgente ripristinata',
    );
    String _temp1 = intl.Intl.pluralLogic(
      updated,
      locale: localeName,
      other: ', $updated aggiornate',
      one: ', 1 aggiornata',
      zero: '',
    );
    return '$_temp0$_temp1';
  }

  @override
  String get moreOptions => 'Altro';

  @override
  String get muted => 'Muto';

  @override
  String get volumeKey => 'Volume (M per il muto)';

  @override
  String get fullScreenKey => 'Schermo intero (F)';

  @override
  String get exitFullScreen => 'Esci da schermo intero';

  @override
  String get ownPlayer => 'Player Zapline (beta)';

  @override
  String get ownPlayerHint =>
      'Cambio canale più rapido e sottotitoli presenti nello stream. Disattivalo se un canale non si vede bene.';

  @override
  String get matchFrameRate => 'Adatta la frequenza dello schermo';

  @override
  String get matchFrameRateHint =>
      'Il TV passa alla frequenza del canale (50 Hz, 24 Hz per i film) per movimenti più fluidi. Alcuni TV si oscurano un attimo nel cambio.';

  @override
  String get preloadNeighbours => 'Cambio canale istantaneo';

  @override
  String get preloadNeighboursHint =>
      'Mentre fai zapping, i canali prima e dopo iniziano a caricarsi. Serve un abbonamento con 2 o più connessioni: con una sola, i canali possono interrompersi.';

  @override
  String get mergeSources => 'Stesso canale da più sorgenti come uno solo';

  @override
  String get mergeSourcesHint =>
      'I canali con la stessa guida e lo stesso nome compaiono una volta; se una sorgente non funziona, parte la successiva.';

  @override
  String versionFrom(String quality, String source) {
    return '$quality · $source';
  }

  @override
  String get miniPlayerKey => 'Mini player (P)';

  @override
  String get backgroundAudio => 'Continua l\'audio uscendo dall\'app';

  @override
  String get backgroundAudioHint =>
      'A schermo spento o in un\'altra app il canale continua come audio, con una notifica per metterlo in pausa.';
}
