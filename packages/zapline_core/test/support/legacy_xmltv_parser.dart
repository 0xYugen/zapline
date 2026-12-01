// The XMLTV parser as it was before it read the text by hand, on
// package:xml's event tokenizer. Kept to check that the hand-written
// scanner gives the same items (xmltv_scanner_test.dart) and to bench it.
import 'dart:async';
import 'dart:convert';

import 'package:xml/xml_events.dart';
import 'package:zapline_core/zapline_core.dart';

class LegacyXmltvParser {
  const LegacyXmltvParser({
    this.from,
    this.to,
    this.onComplete,
    this.wanted,
    this.around,
    this.aroundSpan = const Duration(hours: 12),
  });

  /// Programmes ending before this instant are skipped.
  final DateTime? from;

  /// Programmes starting after this instant are skipped.
  final DateTime? to;

  /// Called when the document's closing `</tv>` has been read: the guide
  /// arrived whole, not cut short somewhere.
  final void Function()? onComplete;

  /// Asked once per `<channel>`: whether its programmes are wanted. Free
  /// guides list thousands of channels a user has a few hundred of; the
  /// programmes of the others are skipped at their start tag, unless they
  /// air within [aroundSpan] of [around] (what is on around now still
  /// tells a guide's channels apart and lines guides up). Programmes of
  /// channels the guide never announced are kept. `null` keeps everything.
  final bool Function(XmltvChannel channel)? wanted;
  final DateTime? around;
  final Duration aroundSpan;

  Stream<XmltvItem> parseBytes(Stream<List<int>> bytes) =>
      // A stray byte that isn't UTF-8 (some free guides have a few) must
      // not lose the whole guide.
      parse(const Utf8Decoder(allowMalformed: true).bind(bytes));

  Stream<XmltvItem> parse(Stream<String> chunks) async* {
    final b = _Builder(from, to)
      ..wanted = wanted
      ..bandFrom = around?.subtract(aroundSpan)
      ..bandTo = around?.add(aroundSpan);
    var whole = false;
    await for (final events in chunks.toXmlEvents()) {
      for (final e in events) {
        if (e is XmlEndElementEvent && e.name == 'tv') whole = true;
        final item = b.handle(e);
        if (item != null) yield item;
      }
    }
    if (whole) onComplete?.call();
  }
}

class _Builder {
  _Builder(this.from, this.to);

  /// The window: a programme outside it is told apart by its times, at its
  /// start tag, and nothing else of it is read.
  final DateTime? from;
  final DateTime? to;

  /// Inside a programme outside the window.
  bool skipping = false;

  /// See [LegacyXmltvParser.wanted]: the ids (lower case) of channels announced
  /// and not wanted, and the band around now kept for them.
  bool Function(XmltvChannel)? wanted;
  DateTime? bandFrom, bandTo;
  final unwanted = <String>{};

  // Channel state
  String? channelId;
  final displayNames = <String>[];
  Uri? channelIcon;

  // Programme state
  String? progChannel;
  DateTime? progStart;
  DateTime? progStop;
  String? title;
  String? desc;
  String? category;
  String? episode;
  Uri? progIcon;

  // Text capture
  String? capturing;
  final text = StringBuffer();

  XmltvItem? handle(XmlEvent e) {
    switch (e) {
      case XmlStartElementEvent(
          :final name,
          :final attributes,
          :final isSelfClosing
        ):
        String? attr(String n) {
          for (final a in attributes) {
            if (a.name == n) return a.value;
          }
          return null;
        }
        switch (name) {
          case 'channel':
            channelId = attr('id');
            displayNames.clear();
            channelIcon = null;
          case 'programme':
            final ch = progChannel = attr('channel');
            final start = progStart =
                parseXmltvTime(attr('start'), channelId: progChannel);
            final stop =
                progStop = parseXmltvTime(attr('stop'), channelId: progChannel);
            title = desc = category = episode = null;
            progIcon = null;
            // A missing stop counts as an hour (see the end tag).
            final end = stop ?? start?.add(const Duration(hours: 1));
            skipping = ch == null ||
                start == null ||
                (from != null && !end!.isAfter(from!)) ||
                (to != null && start.isAfter(to!)) ||
                (unwanted.isNotEmpty &&
                    unwanted.contains(ch.toLowerCase()) &&
                    (bandFrom == null ||
                        !end!.isAfter(bandFrom!) ||
                        !start.isBefore(bandTo!)));
          case _ when skipping:
            break;
          case 'icon':
            final src = Uri.tryParse(attr('src') ?? '');
            if (progChannel != null) {
              progIcon ??= src;
            } else if (channelId != null) {
              channelIcon ??= src;
            }
          case 'display-name' ||
                  'title' ||
                  'desc' ||
                  'category' ||
                  'episode-num'
              when !isSelfClosing:
            // Keep the first of each; additional languages are ignored.
            capturing = name;
            text.clear();
        }
      case XmlTextEvent(:final value) when capturing != null:
        text.write(value);
      case XmlCDATAEvent(:final value) when capturing != null:
        text.write(value);
      case XmlEndElementEvent(:final name):
        if (name == capturing) {
          final v = text.toString().trim();
          switch (name) {
            case 'display-name' when channelId != null && progChannel == null:
              if (v.isNotEmpty) displayNames.add(v);
            case 'title':
              title ??= v;
            case 'desc':
              desc ??= v;
            case 'category':
              category ??= v;
            case 'episode-num':
              episode ??= v;
          }
          capturing = null;
        }
        if (name == 'channel' && channelId != null) {
          final item = XmltvChannel(
            id: channelId!,
            displayNames: List.unmodifiable(displayNames),
            iconUrl: channelIcon,
          );
          channelId = null;
          final w = wanted;
          if (w != null && !w(item)) unwanted.add(item.id.toLowerCase());
          return item;
        }
        if (name == 'programme') {
          final ch = progChannel, start = progStart, stop = progStop;
          progChannel = null;
          if (skipping) {
            skipping = false;
            return null;
          }
          if (ch == null || start == null) return null;
          return XmltvProgramme(Programme(
            channelId: ch,
            start: start,
            // A missing stop is legal; the importer can fix it up from the
            // next programme. Default to one hour.
            stop: stop ?? start.add(const Duration(hours: 1)),
            title: title ?? '',
            description: (desc?.isEmpty ?? true) ? null : desc,
            category: category,
            episode: episode,
            iconUrl: progIcon,
          ));
        }
      default:
        break;
    }
    return null;
  }
}
