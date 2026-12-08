import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../features/recipes/application/state/recipes_list_state.dart';
import '../features/recipes/data_sources/remote/recipe_service.dart';
import '../features/recipes/domain/models/recipe_data_model.dart';
import '../themes/app_tokens.dart';

/// Подготовка для личного рецепта, сохранённого без этих шагов. Справочник
/// открывают до старта: добавлять остановки в авторский таймер не требуется.
class RecipePreparationGuide extends ConsumerStatefulWidget {
  const RecipePreparationGuide({super.key, required this.device});

  final String device;

  @override
  ConsumerState<RecipePreparationGuide> createState() =>
      _RecipePreparationGuideState();
}

class _RecipePreparationGuideState
    extends ConsumerState<RecipePreparationGuide> {
  Future<RecipeData?>? _reference;

  Future<RecipeData?> _load() async {
    final cached = RecipeService.cachedBaseRecipe(widget.device);
    if (cached != null &&
        cached.steps.any((s) => s.stepKey.startsWith('prep-'))) {
      return cached;
    }
    return ref.read(recipeServiceProvider).getBaseRecipe(widget.device);
  }

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: AppSpacing.s2),
      title: Text(texts.brewMethodPreparation),
      onExpansionChanged: (open) {
        if (open) {
          final reference = _load();
          setState(() {
            _reference = reference;
          });
        }
      },
      children: [
        if (_reference != null)
          FutureBuilder<RecipeData?>(
            future: _reference,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              final recipe = snapshot.data;
              if (recipe == null) {
                return Text(snapshot.hasError
                    ? texts.svcLoadFailedNote
                    : texts.brewNoMethodPreparation);
              }
              final items = <Widget>[];
              var beforeWater = true;
              for (var i = 0; i < recipe.steps.length; i++) {
                final step = recipe.steps[i];
                if (step.water > 0) beforeWater = false;
                if (!beforeWater && !step.stepKey.startsWith('prep-')) continue;
                final details = [
                  if (!beforeWater && i > 0)
                    texts.brewPrepAfter(recipe.steps[i - 1].instruction),
                  if (step.tip.isNotEmpty) step.tip,
                ].join('\n');
                items.add(ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(step.instruction),
                  subtitle: details.isEmpty ? null : Text(details),
                ));
              }
              return items.isEmpty
                  ? Text(texts.brewNoMethodPreparation)
                  : Column(children: items);
            },
          ),
      ],
    );
  }
}
