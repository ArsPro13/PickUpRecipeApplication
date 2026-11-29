import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:pick_up_recipe/core/api_client.dart';
import 'package:pick_up_recipe/src/features/packs/application/state/active_packs_state_notifier.dart';

class _PagedPacksApi extends ApiClient {
  _PagedPacksApi() : super(onAuthError: () async {});

  final offsets = <String?>[];
  final replies = <Completer<http.Response>>[];

  @override
  Future<http.Response> getCached(
    String endpoint,
    Map<String, String> queryParams, {
    required String cacheKey,
  }) {
    expect(endpoint, '/packs/params');
    offsets.add(queryParams['offset']);
    final reply = Completer<http.Response>();
    replies.add(reply);
    return reply.future;
  }

  void reply(int request, List<int> ids) {
    replies[request].complete(http.Response(
        jsonEncode([
          for (final id in ids)
            {
              'id': id,
              'user_id': 1,
              'pack_name': 'Pack $id',
              'pack_date': '2026-09-01',
              'pack_image': '',
              'pack_country': 'Brazil',
              'pack_variety': '',
              'pack_sca_score': 0,
            },
        ]),
        200));
  }
}

void main() {
  test('догрузка старой страницы не меняет обновлённый список', () async {
    final api = _PagedPacksApi();
    GetIt.I.registerSingleton<ApiClient>(api);
    addTearDown(() => GetIt.I.reset());
    final notifier = ActivePacksStateNotifier();
    addTearDown(notifier.dispose);

    final firstPage = List.generate(12, (index) => 20 - index);
    final initial = notifier.fetchPacks();
    api.reply(0, firstPage);
    await initial;

    final olderPage = notifier.loadMore();
    final refresh = notifier.fetchPacks();
    expect(api.offsets, ['0', '12', '0']);
    final updatedPage = [21, ...firstPage.take(11)];
    api.reply(2, updatedPage);
    await refresh;

    api.reply(1, [8, 7]);
    await olderPage;
    expect(notifier.state.activePacks.map((pack) => pack.packId), updatedPage);
  });
}
