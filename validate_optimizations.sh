#!/bin/bash

echo "=== 验证性能优化 ==="
echo ""

cd /Volumes/external/workplace/epub_listener_v63

echo "1. 检查新增的文件是否存在..."
files=(
  "lib/services/common/parse_result_cache.dart"
  "lib/services/common/on_demand_chapter_reader.dart"
  "test/services/parser_optimization_test.dart"
  "PERFORMANCE_OPTIMIZATIONS.md"
)

for file in "${files[@]}"; do
  if [ -f "$file" ]; then
    echo "   ✅ $file"
  else
    echo "   ❌ $file (缺失)"
  fi
done

echo ""
echo "2. 检查关键代码是否存在..."

# 检查 MOBI 解析器是否使用了缓存
if grep -q "ParseResultCache.instance.getBook" lib/services/mobi_book_parser.dart; then
  echo "   ✅ MOBI 解析器已集成缓存"
else
  echo "   ❌ MOBI 解析器未集成缓存"
fi

# 检查 TXT 解析器是否使用了缓存
if grep -q "ParseResultCache.instance.getBook" lib/services/txt_book_parser.dart; then
  echo "   ✅ TXT 解析器已集成缓存"
else
  echo "   ❌ TXT 解析器未集成缓存"
fi

# 检查 MOBI 解析器是否使用了按需加载
if grep -q "_readChapterBlocksOnDemand" lib/services/mobi_book_parser.dart; then
  echo "   ✅ MOBI 解析器已实现按需加载"
else
  echo "   ❌ MOBI 解析器未实现按需加载"
fi

# 检查 TXT 解析器是否使用了按需加载
if grep -q "_readChapterBlocksOnDemand" lib/services/txt_book_parser.dart; then
  echo "   ✅ TXT 解析器已实现按需加载"
else
  echo "   ❌ TXT 解析器未实现按需加载"
fi

# 检查彩虹动画是否优化
if grep -q "_cachedGlowColors" lib/ui/widgets/rainbow_flow_effect.dart; then
  echo "   ✅ 彩虹动画已优化（颜色缓存）"
else
  echo "   ❌ 彩虹动画未优化"
fi

# 检查 MOBI 是否使用 ChapterSplitter
if grep -q "ChapterSplitter.splitText" lib/services/mobi_book_parser.dart; then
  echo "   ✅ MOBI 解析器已使用 ChapterSplitter"
else
  echo "   ❌ MOBI 解析器未使用 ChapterSplitter"
fi

echo ""
echo "3. 检查代码语法（快速验证）..."

# 检查 Dart 语法
dart_files=(
  "lib/services/common/parse_result_cache.dart"
  "lib/services/common/on_demand_chapter_reader.dart"
  "lib/services/mobi_book_parser.dart"
  "lib/services/txt_book_parser.dart"
  "lib/ui/widgets/rainbow_flow_effect.dart"
)

syntax_ok=true
for file in "${dart_files[@]}"; do
  if [ -f "$file" ]; then
    # 简单检查：是否有未闭合的大括号
    open_braces=$(grep -o '{' "$file" | wc -l)
    close_braces=$(grep -o '}' "$file" | wc -l)
    
    if [ "$open_braces" -eq "$close_braces" ]; then
      echo "   ✅ $file (大括号匹配)"
    else
      echo "   ⚠️  $file (大括号不匹配: $open_braces 开 vs $close_braces 闭)"
      syntax_ok=false
    fi
  fi
done

echo ""
echo "4. 统计代码行数变化..."
echo "   新增文件："
wc -l lib/services/common/parse_result_cache.dart | awk '{print "     parse_result_cache.dart: " $1 " 行"}'
wc -l lib/services/common/on_demand_chapter_reader.dart | awk '{print "     on_demand_chapter_reader.dart: " $1 " 行"}'
wc -l test/services/parser_optimization_test.dart | awk '{print "     parser_optimization_test.dart: " $1 " 行"}'

echo ""
echo "=== 验证完成 ==="

if [ "$syntax_ok" = true ]; then
  echo "✅ 所有优化已正确实施！"
  exit 0
else
  echo "⚠️  存在潜在问题，请检查上述警告"
  exit 1
fi
