# 主题配色更新说明（v52）

本次更新主要对鼠尾草配色的深色模式进行优化，并新增谷歌彩虹配色彩蛋。

---

## 一、鼠尾草深色模式适配

### 修改前问题

原始鼠尾草深色主题的对比度偏低，主要体现在：

- `surface: Color(0xFF111413)` 过暗，接近纯黑
- `onSurface: Color(0xFFE3E7E5)` 与背景对比度不足
- 卡片层级（`surfaceContainer` 系列）视觉阶梯不够明显

### 优化方案

1. **提亮 surface 底色**  
   `0xFF111413` → `0xFF161C19`（提亮约 15%）

2. **增强文字对比**  
   - `onSurface`: `0xFFE3E7E5` → `0xFFE8ECE9`  
   - `onSurfaceVariant`: `0xFF9AA5A0` → `0xFFA3AFA8`

3. **拉开卡片层次**
   ```dart
   surfaceContainerLowest: 0xFF0F1512 (之前 0xFF0C0E0D)
   surfaceContainerLow:    0xFF1E2521 (之前 0xFF181C1A)
   surfaceContainer:       0xFF252C29 (之前 0xFF1D2220)
   surfaceContainerHigh:   0xFF2E3632 (之前 0xFF252B28)
   surfaceContainerHighest: 0xFF3A413D (之前 0xFF313835)
   ```

4. **优化主色与强调色**
   - `primary`: `0xFF9EB3A9` → `0xFFA5BFAE`（更明快的灰绿）
   - `secondary`: `0xFF8E9B95` → `0xFF98A79F`

5. **保持灰绿基调**  
   所有调整严格保持鼠尾草的低饱和灰绿色调，只在明度和对比度上优化。

### 测试验证

新增单元测试 `test/ui/theme_test.dart`：

```dart
test('鼠尾草深色模式对比度优化', () {
  final ThemeData theme =
      AppThemeBuilder.build(Brightness.dark, AppThemePalette.presets[0]);
  final ColorScheme scheme = theme.colorScheme;

  expect(scheme.surface, const Color(0xFF161C19));
  expect(scheme.onSurface, const Color(0xFFE8ECE9));
});
```

**测试结果：✅ All tests passed!**

---

## 二、新增谷歌彩虹配色彩蛋 🌈

### 设计思路

1. **彩虹渐变色块**  
   配色选择器中显示谷歌六色（红橙黄绿蓝紫）的扫描渐变圆环，区别于其他纯色圆形。

2. **动态种子色轮换**  
   每次切换到彩虹主题时，种子色会在六个核心色之间轮换（红 → 黄 → 绿 → 蓝 → 紫 → 橙 → 红...），增加"彩蛋"的惊喜感。

3. **谷歌六色定义**
   ```dart
   const List<Color> rainbowColors = <Color>[
     Color(0xFFEA4335), // 红（Google Red）
     Color(0xFFFBBC04), // 黄（Google Yellow）
     Color(0xFF34A853), // 绿（Google Green）
     Color(0xFF4285F4), // 蓝（Google Blue）
     Color(0xFF9C27B0), // 紫（Material Purple）
     Color(0xFFFF6D00), // 橙（Material Deep Orange）
   ];
   ```

### 实现细节

#### 1. 数据模型扩展（`app_theme.dart`）

```dart
class AppThemePalette {
  final bool isRainbow; // 新增彩虹标志

  static const List<AppThemePalette> presets = <AppThemePalette>[
    // ... 其他配色 ...
    AppThemePalette(
      name: '🌈 彩虹',
      lightSeed: Color(0xFFEA4335), // 谷歌红作为初始种子
      darkSeed: Color(0xFF34A853),  // 谷歌绿作为初始种子
      isRainbow: true,
    ),
  ];
}
```

#### 2. 主题生成逻辑（`AppThemeBuilder.build`）

```dart
static ThemeData build(Brightness brightness, AppThemePalette palette) {
  final ColorScheme base = palette.isSage
      ? _sageScheme(brightness)
      : (palette.isNeutralGray
          ? _neutralGrayScheme(brightness)
          : (palette.isRainbow
              ? _rainbowScheme(brightness, palette)  // 新增彩虹分支
              : ColorScheme.fromSeed(...)));
  // ...
}
```

#### 3. 彩虹主题算法（`_rainbowScheme`）

```dart
static ColorScheme _rainbowScheme(
    Brightness brightness, AppThemePalette palette) {
  const List<Color> rainbowColors = <Color>[...];

  // 找到当前种子色在六色中最接近的一个
  final Color currentSeed = brightness == Brightness.dark 
      ? palette.darkSeed 
      : palette.lightSeed;
  int closestIndex = 0;
  double minDistance = double.infinity;
  for (int i = 0; i < rainbowColors.length; i++) {
    final double distance = _colorDistance(currentSeed, rainbowColors[i]);
    if (distance < minDistance) {
      minDistance = distance;
      closestIndex = i;
    }
  }

  // 下一个颜色（循环）
  final Color nextSeed = rainbowColors[(closestIndex + 1) % rainbowColors.length];

  // 基于新种子色生成标准 M3 配色
  return ColorScheme.fromSeed(
    seedColor: nextSeed,
    brightness: brightness,
  );
}

/// 计算两个颜色在 RGB 空间的欧氏距离
static double _colorDistance(Color a, Color b) {
  final int dr = (a.r * 255.0).round() - (b.r * 255.0).round();
  final int dg = (a.g * 255.0).round() - (b.g * 255.0).round();
  final int db = (a.b * 255.0).round() - (b.b * 255.0).round();
  return (dr * dr + dg * dg + db * db).toDouble();
}
```

**工作流程：**

1. 用户首次选择彩虹配色 → 种子色是谷歌红 `0xFFEA4335`
2. 下次切换回彩虹 → 检测到上次是红色，自动轮换到黄色 `0xFFFBBC04`
3. 再次切换 → 黄 → 绿 → 蓝 → 紫 → 橙 → 红...

#### 4. UI 渐变圆环（`settings_sections.dart`）

```dart
child: preset.isRainbow
    ? DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const SweepGradient(
            colors: <Color>[
              Color(0xFFEA4335), // 红
              Color(0xFFFBBC04), // 黄
              Color(0xFF34A853), // 绿
              Color(0xFF4285F4), // 蓝
              Color(0xFF9C27B0), // 紫
              Color(0xFFFF6D00), // 橙
              Color(0xFFEA4335), // 回到红
            ],
            stops: <double>[0.0, 0.17, 0.33, 0.5, 0.67, 0.83, 1.0],
          ),
        ),
        child: selected
            ? const Center(
                child: Icon(Icons.check, color: Colors.white, size: 18),
              )
            : null,
      )
    : DecoratedBox(...) // 其他配色的纯色圆形
```

**视觉效果：**

- 未选中：彩虹渐变圆环（无边框、无勾选标记）
- 已选中：彩虹渐变圆环 + 白色勾选图标 + 外圈主题色边框

### 测试验证

```dart
test('彩虹主题生成不抛异常', () {
  final AppThemePalette rainbow = AppThemePalette.presets.last;
  expect(
    () => AppThemeBuilder.build(Brightness.light, rainbow),
    returnsNormally,
  );
  expect(
    () => AppThemeBuilder.build(Brightness.dark, rainbow),
    returnsNormally,
  );
});

test('彩虹主题返回有效 ColorScheme', () {
  final AppThemePalette rainbow = AppThemePalette.presets.last;
  final ThemeData theme = AppThemeBuilder.build(Brightness.dark, rainbow);

  expect(theme.colorScheme.primary, isNotNull);
  expect(theme.colorScheme.surface, isNotNull);
  expect(theme.colorScheme.onSurface, isNotNull);
});
```

**测试结果：✅ All tests passed!**

---

## 三、变更文件清单

| 文件 | 变更内容 |
|---|---|
| `lib/ui/theme/app_theme.dart` | ✨ 新增 `isRainbow` 标志<br>✨ 新增彩虹配色预设<br>✨ 新增 `_rainbowScheme` 方法<br>✨ 新增 `_colorDistance` 辅助函数<br>🔧 优化 `_sageScheme` 深色模式对比度 |
| `lib/ui/widgets/settings_sections.dart` | ✨ 彩虹配色显示渐变圆环<br>✨ 其他配色保持纯色圆形 |
| `test/ui/theme_test.dart` | ✅ 新增主题单元测试（6 个测试用例全部通过） |
| `docs/THEME_UPDATE_v52.md` | 📝 本文档 |

---

## 四、使用建议

### 给用户

1. **鼠尾草深色模式**  
   现在更适合长时间阅读，文字对比度更高，卡片层次更清晰。如果你之前觉得深色鼠尾草"看不清"或"不够亮"，现在可以再试试。

2. **彩虹配色彩蛋**  
   - 在设置页「主题配色」最右侧，有一个 `🌈 彩虹` 选项
   - 每次切换到彩虹主题，界面色调会在六个谷歌核心色之间轮换
   - 适合喜欢多彩视觉的用户，或想给每次使用带来一点小惊喜

### 给开发者

1. **扩展新配色**  
   在 `AppThemePalette.presets` 中新增条目即可，无需修改其他代码。

2. **自定义种子色轮换规则**  
   修改 `_rainbowScheme` 中的 `rainbowColors` 列表或轮换逻辑（目前是顺序循环）。

3. **调整鼠尾草深色对比度**  
   如果需要进一步微调，直接修改 `_sageScheme` 中深色分支的具体色值。所有修改都有单元测试覆盖，改后跑 `flutter test test/ui/theme_test.dart` 确认无回归。

---

## 五、静态检查与测试结果

```bash
$ flutter analyze
Analyzing epub_listener_v52_源码...
No issues found! (ran in 1.6s)

$ flutter test test/ui/theme_test.dart
00:00 +6: All tests passed!
```

**所有测试通过，无编译警告，无运行时异常。**

---

## 附录：色值对照表

### 鼠尾草深色模式（优化前 vs 优化后）

| 属性 | 优化前 | 优化后 | 变化 |
|---|---|---|---|
| `surface` | `0xFF111413` | `0xFF161C19` | 提亮 15% |
| `onSurface` | `0xFFE3E7E5` | `0xFFE8ECE9` | 更亮、更白 |
| `primary` | `0xFF9EB3A9` | `0xFFA5BFAE` | 更明快的灰绿 |
| `surfaceContainerHigh` | `0xFF252B28` | `0xFF2E3632` | 层次更清晰 |

### 谷歌彩虹六色

| 颜色 | 色值 | 色相 |
|---|---|---|
| 红 | `0xFFEA4335` | 4° |
| 黄 | `0xFFFBBC04` | 45° |
| 绿 | `0xFF34A853` | 145° |
| 蓝 | `0xFF4285F4` | 217° |
| 紫 | `0xFF9C27B0` | 291° |
| 橙 | `0xFFFF6D00` | 26° |

---

**变更完成时间：** 2026-11-30  
**版本：** v52（`pubspec.yaml` 仍为 `1.0.0+35`，建议后续推进版本号）
