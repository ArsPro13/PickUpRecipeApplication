import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:pick_up_recipe/l10n/app_localizations.dart';
import 'package:pick_up_recipe/routing/app_router.dart';
import 'package:pick_up_recipe/src/features/inserting_pack_info/application/inserting_pack_info_state.dart';
import 'package:pick_up_recipe/src/features/inserting_pack_info/presentation/inserting_pack_info_widget.dart';
import 'package:pick_up_recipe/src/general_widgets/app_layout.dart';

@RoutePage()
class RecognitionCameraPage extends ConsumerStatefulWidget {
  const RecognitionCameraPage({super.key});

  @override
  ConsumerState<RecognitionCameraPage> createState() =>
      _RecognitionCameraPageState();
}

class _RecognitionCameraPageState extends ConsumerState<RecognitionCameraPage> {
  @override
  void initState() {
    super.initState();
    ref.listenManual<int?>(
      formNotifierProvider.select((state) => state.savedPackId),
      (_, packId) {
        if (packId == null) return;
        // Сброс формы выполняется после уведомления об успешном сохранении.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
          ref.read(formNotifierProvider.notifier).cleanForm();
          context.router.replace(CoffeeRoute(packId: packId));
        });
      },
      fireImmediately: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScreen(
      title: AppLocalizations.of(context).packFormTitle,
      body: const [InsertingPackInfoWidget()],
    );
  }
}
