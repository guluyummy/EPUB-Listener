# CHANGELOG v70 - 彩虹动画重构 & MOBI 调试

**版本号**: 1.0.0+70  
**发布日期**: 2026年12月2日  
**构建状态**: ⏳ 编译中

---

## 🎨 彩虹动画重构

### 问题反馈
1. 彩虹颜色之间有空隙，不够饱满
2. 动画在某些时候会翻转（视觉上不连续）
3. 颜色过渡不够平滑

### 解决方案

#### 1. 优化颜色方案
```dart
// 旧颜色（Google 品牌色系）
Color(0xFFEA4335), // 红
Color(0xFFFBBC04), // 黄
Color(0xFF34A853), // 绿
Color(0xFF4285F4), // 蓝
Color(0xFF9C27B0), // 紫
Color(0xFFFF6D00), // 橙
Color(0xFFEA4335), // 红

// 新颜色（标准彩虹色谱）
Color(0xFFFF0000), // 红 (纯红)
Color(0xFFFF7F00), // 橙
Color(0xFFFFFF00), // 黄 (纯黄)
Color(0xFF00FF00), // 绿 (纯绿)
Color(0xFF00FFFF), // 青
Color(0xFF0000FF), // 蓝 (纯蓝)
Color(0xFF8B00FF), // 紫
Color(0xFFFF0000), // 红 (循环)
```

**改进点**:
- ✅ 使用纯色（RGB 通道 0 或 255），颜色更鲜艳
- ✅ 8 个颜色点，覆盖更完整
- ✅ 颜色间隔更均匀，过渡更平滑
- ✅ 首尾完全相同，无缝循环

#### 2. 动画方向验证
```dart
// 确保顺时针旋转，不翻转
final double angle = -math.pi / 2 + progress * math.pi * 2;

SweepGradient(
  startAngle: angle,           // 起点
  endAngle: angle + math.pi * 2, // 终点（顺时针 360°）
  colors: colors,
  stops: [0.0, 0.143, 0.286, 0.429, 0.571, 0.714, 0.857, 1.0],
)
```

**技术说明**:
- `progress` 从 0.0 → 1.0 线性增长
- `angle` 从 -π/2 (顶部) 顺时针旋转到 3π/2
- `SweepGradient` 保证顺时针渲染
- 无翻转、无跳跃

---

## 🐛 MOBI 导入调试

### 问题
- MOBI/AZW 文件无法导入
- 没有任何错误提示
- 用户无法得知失败原因

### 调试改进

#### 1. 添加详细日志
```dart
debugPrint('[Bookshelf] 开始选择文件...');
debugPrint('[Bookshelf] 文件选择器返回: ${picked.length} 个文件');
debugPrint('[Bookshelf] 选中文件: ${file.name}, 路径: ${file.path}, 大小: ${file.size} bytes');
debugPrint('[Bookshelf] 导入返回 null 或页面已卸载');
debugPrint('[Bookshelf] 导入失败: $e');
debugPrint('[Bookshelf] 堆栈: $stackTrace');
```

#### 2. 改进错误提示
```dart
ScaffoldMessenger.of(context).showSnackBar(
  SnackBar(
    content: Text('导入失败: $e'),
    duration: const Duration(seconds: 5),  // 延长显示时间
  ),
);
```

#### 3. 诊断步骤

**现在请测试并提供以下信息**:

1. **打开 Xcode Console**
   - 连接设备
   - Window → Devices and Simulators
   - 查看实时日志

2. **尝试导入 MOBI**
   - 点击"导入书籍"
   - 选择 MOBI 文件
   - 观察控制台输出

3. **记录日志信息**
   ```
   [Bookshelf] 开始选择文件...
   [Bookshelf] 文件选择器返回: ? 个文件
   [Bookshelf] 选中文件: ?, 路径: ?, 大小: ?
   [MOBI] 开始解析: ?
   [MOBI] 错误: ?
   ```

### 可能的问题原因

#### 情况 1: 文件选择器不支持 MOBI
- **现象**: 文件选择器中看不到 MOBI 文件
- **原因**: iOS 文件类型注册问题
- **解决**: 需要在 Info.plist 中添加 UTType

#### 情况 2: 文件路径访问失败
- **现象**: `file.path` 为 null
- **原因**: iOS 沙盒限制
- **解决**: 使用字节流导入

#### 情况 3: MOBI 解析失败
- **现象**: 有路径但解析出错
- **原因**: 文件格式不兼容或有 DRM
- **解决**: 验证文件格式，去除 DRM

#### 情况 4: 文件过大超时
- **现象**: 大文件导入时无响应
- **原因**: Isolate 超时或内存不足
- **解决**: 优化解析器，增加超时限制

---

## 📋 测试清单

### 彩虹动画测试

- [ ] 颜色是否更鲜艳饱满
- [ ] 颜色之间是否无空隙
- [ ] 动画是否始终顺时针
- [ ] 是否有翻转或跳跃现象
- [ ] 循环衔接是否无缝

### MOBI 导入测试

- [ ] 文件选择器能否看到 MOBI 文件
- [ ] 选择文件后是否有反应
- [ ] 是否有错误提示（SnackBar）
- [ ] Xcode Console 是否有日志
- [ ] 其他格式（EPUB/TXT）是否正常

---

## 🔍 下一步行动

根据测试结果，我们可能需要：

1. **添加 UTType 声明**（如果选择器看不到文件）
2. **修复 MOBI 解析器**（如果解析出错）
3. **优化错误处理**（如果日志不够详细）
4. **调整动画参数**（如果彩虹效果不理想）

---

## 📝 相关文件

| 文件 | 修改内容 |
|------|---------|
| `lib/ui/theme/app_theme.dart` | ✅ 彩虹颜色方案重构 |
| `lib/ui/pages/bookshelf_page.dart` | ✅ 添加详细导入日志 |
| `pubspec.yaml` | ✅ 版本号 1.0.0+70 |

---

Co-Authored-By: Claude Code <noreply@anthropic.com>
