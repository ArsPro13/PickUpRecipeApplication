import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/recipe_data_model.dart';
import '../models/recipe_step_model.dart';

// В JSON виртуальной машины целая доза может быть 15.0, а в вебе — 15.
// Сохранённая на одном устройстве основа должна читаться на другом.
num? _number(double? value) =>
    value != null && value == value.truncate() ? value.toInt() : value;

/// Только то, что меняет пересчёт. Номер версии, пачка и история завариваний
/// принадлежат открытой карточке даже при возврате к исходному объёму.
Map<String, dynamic> _parameters(RecipeData recipe, {required bool withIds}) =>
    {
      'water': recipe.water,
      'time': recipe.time,
      'load': _number(recipe.load),
      'temperature': _number(recipe.temperature),
      'grinder_id': recipe.grinderId,
      'grind_step': recipe.grindStep,
      'grind_sub_step': recipe.grindSubStep,
      'steps': [
        for (final step in recipe.steps)
          if (withIds) step.toJson() else (step.toJson()..remove('id')),
      ],
    };

/// Если человек изменил дозу, шаг или помол, новая редакция сама становится
/// основой. Название, заметки и присвоенные сервером id шагов этому не мешают.
String scaleSignature(RecipeData recipe) => sha256
    .convert(utf8.encode(jsonEncode([
      recipe.device,
      recipe.grindDescriptor,
      _parameters(recipe, withIds: false),
    ])))
    .toString();

Map<String, dynamic> recipeScaleBasis(RecipeData source, RecipeData result) => {
      'source': _parameters(source, withIds: true),
      'signature': scaleSignature(result),
    };

RecipeData scalingSource(RecipeData recipe) {
  final basis = recipe.scaleBasis;
  if (basis == null || basis['signature'] != scaleSignature(recipe)) {
    return recipe;
  }
  final source = basis['source'];
  if (source is! Map<String, dynamic>) return recipe;
  try {
    final restored = copyRecipe(recipe)
      ..scaleBasis = null
      ..water = (source['water'] as num).toInt()
      ..load = (source['load'] as num).toDouble()
      ..time = (source['time'] as num).toInt()
      ..temperature = (source['temperature'] as num?)?.toDouble()
      ..grinderId = (source['grinder_id'] as num).toInt()
      ..grindStep = source['grind_step'] as String
      ..grindSubStep = source['grind_sub_step'] as String?
      ..steps = [
        for (final step in source['steps'] as List)
          RecipeStep.fromJson(step as Map<String, dynamic>),
      ];
    if (restored.water > 0 && restored.load > 0 && restored.steps.isNotEmpty) {
      return restored;
    }
  } on TypeError {
    // Неполная или незнакомая основа: сам рецепт по-прежнему пригоден.
  }
  return recipe;
}

/// Старую версию можно связать с основой, если пересчёт точно воспроизводит
/// её тело. Идём к более ранним версиям: прежний клиент мог несколько раз
/// подряд сохранить округлённый результат как самостоятельный рецепт.
RecipeData recoverScaleSource(
  RecipeData recipe,
  Iterable<RecipeData> candidates,
  RecipeData Function(RecipeData source, int water) replay,
) {
  var target = recipe;
  while (target.packId != 0 && target.scaleBasis == null) {
    final signature = scaleSignature(target);
    RecipeData? match;
    for (final candidate in candidates) {
      if (candidate.device != target.device ||
          candidate.water == target.water) {
        continue;
      }
      if (candidate.packId != 0 &&
          (candidate.packId != target.packId || candidate.id >= target.id)) {
        continue;
      }
      // Версии до появления подготовки рассчитывались из того же каталога,
      // но без шагов prep-*. Убираем их только для проверяемого повтора.
      var previous = candidate;
      if (candidate.packId == 0 &&
          candidate.steps.any((s) => s.stepKey.startsWith('prep-')) &&
          !target.steps.any((s) => s.stepKey.startsWith('prep-'))) {
        previous = copyRecipe(candidate)
          ..steps.removeWhere((s) => s.stepKey.startsWith('prep-'));
        for (var i = 0; i < previous.steps.length; i++) {
          previous.steps[i].seqNum = candidate.steps.first.seqNum + i;
        }
      }
      if (scaleSignature(replay(previous, target.water)) == signature) {
        match = previous;
        break;
      }
    }
    if (match == null) break;
    target = match;
  }
  if (identical(target, recipe)) return recipe;
  final source = scalingSource(target);
  // Сохраняем номер открытой версии, её пачку, название и заметки.
  return scalingSource(
      copyRecipe(recipe)..scaleBasis = recipeScaleBasis(source, recipe));
}
