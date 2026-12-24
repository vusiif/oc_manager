import 'dart:math';

/// 差异类型
enum DiffType {
  added, // 新增行（当前有，历史无）
  deleted, // 删除行（历史有，当前无）
  unchanged, // 保持不变
}

/// 单行差异结果
class DiffLine {
  final DiffType type;
  final String text;
  final int? oldLineNumber;
  final int? newLineNumber;

  const DiffLine({
    required this.type,
    required this.text,
    this.oldLineNumber,
    this.newLineNumber,
  });
}

/// 纯 Dart 轻量文本差异对比工具 (HISTORY-002)
class TextDiffUtil {
  /// 对比旧文本与新文本，生成行级差异列表
  static List<DiffLine> computeLineDiff(String oldText, String newText) {
    final normalizedOld = oldText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final normalizedNew = newText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');

    final oldLines = normalizedOld.isEmpty
        ? <String>[]
        : normalizedOld.split('\n');
    final newLines = normalizedNew.isEmpty
        ? <String>[]
        : normalizedNew.split('\n');

    final n = oldLines.length;
    final m = newLines.length;

    // 空文本特殊处理
    if (n == 0 && m == 0) return const [];
    if (n == 0) {
      return List.generate(
        m,
        (i) => DiffLine(
          type: DiffType.added,
          text: newLines[i],
          newLineNumber: i + 1,
        ),
      );
    }
    if (m == 0) {
      return List.generate(
        n,
        (i) => DiffLine(
          type: DiffType.deleted,
          text: oldLines[i],
          oldLineNumber: i + 1,
        ),
      );
    }

    // 先剥离公共前后缀，缩小 DP 矩阵尺寸，使大文档局部编辑也能执行精确 LCS
    int prefix = 0;
    while (prefix < n && prefix < m && oldLines[prefix] == newLines[prefix]) {
      prefix++;
    }

    int suffix = 0;
    while (suffix < (n - prefix) &&
        suffix < (m - prefix) &&
        oldLines[n - 1 - suffix] == newLines[m - 1 - suffix]) {
      suffix++;
    }

    final result = <DiffLine>[];

    // 1. 公共前缀
    for (int i = 0; i < prefix; i++) {
      result.add(
        DiffLine(
          type: DiffType.unchanged,
          text: oldLines[i],
          oldLineNumber: i + 1,
          newLineNumber: i + 1,
        ),
      );
    }

    // 2. 中间差异区域
    final midOld = oldLines.sublist(prefix, n - suffix);
    final midNew = newLines.sublist(prefix, m - suffix);
    final midN = midOld.length;
    final midM = midNew.length;

    if (midN == 0 && midM > 0) {
      for (int j = 0; j < midM; j++) {
        result.add(
          DiffLine(
            type: DiffType.added,
            text: midNew[j],
            newLineNumber: prefix + j + 1,
          ),
        );
      }
    } else if (midM == 0 && midN > 0) {
      for (int i = 0; i < midN; i++) {
        result.add(
          DiffLine(
            type: DiffType.deleted,
            text: midOld[i],
            oldLineNumber: prefix + i + 1,
          ),
        );
      }
    } else if (midN > 0 && midM > 0) {
      if (midN * midM > 400000) {
        result.addAll(
          _computeFastDiff(
            midOld,
            midNew,
            oldOffset: prefix,
            newOffset: prefix,
          ),
        );
      } else {
        final dp = List.generate(midN + 1, (_) => List.filled(midM + 1, 0));
        for (int i = 0; i < midN; i++) {
          for (int j = 0; j < midM; j++) {
            if (midOld[i] == midNew[j]) {
              dp[i + 1][j + 1] = dp[i][j] + 1;
            } else {
              dp[i + 1][j + 1] = max(dp[i + 1][j], dp[i][j + 1]);
            }
          }
        }

        final midResult = <DiffLine>[];
        int i = midN;
        int j = midM;

        while (i > 0 || j > 0) {
          if (i > 0 && j > 0 && midOld[i - 1] == midNew[j - 1]) {
            midResult.add(
              DiffLine(
                type: DiffType.unchanged,
                text: midOld[i - 1],
                oldLineNumber: prefix + i,
                newLineNumber: prefix + j,
              ),
            );
            i--;
            j--;
          } else if (j > 0 && (i == 0 || dp[i][j - 1] >= dp[i - 1][j])) {
            midResult.add(
              DiffLine(
                type: DiffType.added,
                text: midNew[j - 1],
                newLineNumber: prefix + j,
              ),
            );
            j--;
          } else if (i > 0 && (j == 0 || dp[i][j - 1] < dp[i - 1][j])) {
            midResult.add(
              DiffLine(
                type: DiffType.deleted,
                text: midOld[i - 1],
                oldLineNumber: prefix + i,
              ),
            );
            i--;
          }
        }

        result.addAll(midResult.reversed);
      }
    }

    // 3. 公共后缀
    for (int k = 0; k < suffix; k++) {
      final oldIdx = n - suffix + k;
      final newIdx = m - suffix + k;
      result.add(
        DiffLine(
          type: DiffType.unchanged,
          text: oldLines[oldIdx],
          oldLineNumber: oldIdx + 1,
          newLineNumber: newIdx + 1,
        ),
      );
    }

    return result;
  }

  /// 快速启发式比对（应对超大差异区）
  static List<DiffLine> _computeFastDiff(
    List<String> oldLines,
    List<String> newLines, {
    int oldOffset = 0,
    int newOffset = 0,
  }) {
    final result = <DiffLine>[];
    final minLen = min(oldLines.length, newLines.length);

    for (int i = 0; i < minLen; i++) {
      if (oldLines[i] == newLines[i]) {
        result.add(
          DiffLine(
            type: DiffType.unchanged,
            text: oldLines[i],
            oldLineNumber: oldOffset + i + 1,
            newLineNumber: newOffset + i + 1,
          ),
        );
      } else {
        result.add(
          DiffLine(
            type: DiffType.deleted,
            text: oldLines[i],
            oldLineNumber: oldOffset + i + 1,
          ),
        );
        result.add(
          DiffLine(
            type: DiffType.added,
            text: newLines[i],
            newLineNumber: newOffset + i + 1,
          ),
        );
      }
    }

    if (oldLines.length > minLen) {
      for (int i = minLen; i < oldLines.length; i++) {
        result.add(
          DiffLine(
            type: DiffType.deleted,
            text: oldLines[i],
            oldLineNumber: oldOffset + i + 1,
          ),
        );
      }
    } else if (newLines.length > minLen) {
      for (int i = minLen; i < newLines.length; i++) {
        result.add(
          DiffLine(
            type: DiffType.added,
            text: newLines[i],
            newLineNumber: newOffset + i + 1,
          ),
        );
      }
    }

    return result;
  }
}
