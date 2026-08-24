// One corrupt saved record must cost ONE record, not the whole collection.
//
// These stores used to decode the entire list inside a single try/catch that
// returned [] on any failure. Because the pages write the collection back after
// almost any edit, that empty list then overwrote the real data and the user's
// library / playlists / presets were permanently gone. These tests pin the
// per-record behaviour so that cannot come back.
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sounds_good/modules/music/music_library.dart';
import 'package:sounds_good/modules/playground/preset_store.dart';
import 'package:sounds_good/audio/sg_audio_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('music library: a corrupt row is skipped, the good rows survive', () async {
    // Two valid MediaStore tracks (no local path, so no file check to satisfy)
    // with one unreadable row wedged between them.
    Map<String, dynamic> track(String id) => {
          'id': id, 'name': '$id.mp3', 'path': '',
          'mediaUri': 'content://media/external/audio/media/$id',
        };
    SharedPreferences.setMockInitialValues({
      'sg_music_library_v1': jsonEncode([
        track('a'),
        {'name': 'no id field — this row throws'},
        track('b'),
      ]),
    });

    final loaded = await MusicLibraryStore().load();
    expect(loaded.length, 2, reason: 'the two good tracks must survive');
    expect(loaded.map((t) => t.id), containsAll(<String>['a', 'b']));
  });

  test('music playlists: a corrupt row is skipped; a null trackIds is tolerated',
      () async {
    SharedPreferences.setMockInitialValues({
      'sg_music_playlists_v1': jsonEncode([
        {'id': 'p1', 'name': 'Good', 'trackIds': ['t1', 't2']},
        {'id': 'p2', 'name': 'No track list'}, // trackIds missing entirely
        {'name': 'no id — throws'},
        {'id': 'p3', 'name': 'Also good', 'trackIds': <String>[]},
      ]),
    });

    final loaded = await MusicPlaylistStore().load();
    expect(loaded.map((p) => p.id), <String>['p1', 'p2', 'p3'],
        reason: 'only the row with no id should be dropped');
    expect(loaded[1].trackIds, isEmpty,
        reason: 'a missing trackIds becomes an empty playlist, not a lost one');
  });

  test('presets: a corrupt row is skipped and an out-of-range enum is clamped',
      () async {
    Map<String, dynamic> preset(String name, {int mode = 0, int wave = 0}) => {
          'name': name, 'mode': mode, 'carrier': 200.0, 'beat': 10.0,
          'waveform': wave, 'volL': 0.5, 'volR': 0.5, 'volume': 7,
        };
    SharedPreferences.setMockInitialValues({
      'sg_user_presets_v1': jsonEncode([
        preset('Good'),
        preset('Enum out of range', mode: 99, wave: 42), // must clamp, not throw
        {'name': 'missing every numeric field'},          // must be skipped
        preset('Also good', mode: 1),
      ]),
    });

    final loaded = await PresetStore().load();
    expect(loaded.map((p) => p.name),
        <String>['Good', 'Enum out of range', 'Also good']);
    expect(loaded[1].mode, SgMode.values.first,
        reason: 'an impossible enum index falls back rather than crashing');
    expect(loaded[2].mode, SgMode.isochronic);
  });

  test('a wholly unreadable blob returns empty rather than throwing', () async {
    SharedPreferences.setMockInitialValues({
      'sg_music_library_v1': 'this is not json at all',
    });
    expect(await MusicLibraryStore().load(), isEmpty);
  });
}
