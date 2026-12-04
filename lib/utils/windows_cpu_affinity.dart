import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';

typedef _GetCurrentProcessNative = IntPtr Function();
typedef _GetCurrentProcessDart = int Function();

typedef _SetProcessAffinityMaskNative = Int32 Function(
  IntPtr hProcess,
  UintPtr dwProcessAffinityMask,
);
typedef _SetProcessAffinityMaskDart = int Function(
  int hProcess,
  int dwProcessAffinityMask,
);

typedef _GetSystemCpuSetInformationNative = Int32 Function(
  Pointer<Uint8> information,
  Uint32 bufferLength,
  Pointer<Uint32> returnedLength,
  IntPtr process,
  Uint32 flags,
);
typedef _GetSystemCpuSetInformationDart = int Function(
  Pointer<Uint8> information,
  int bufferLength,
  Pointer<Uint32> returnedLength,
  int process,
  int flags,
);

typedef _LocalAllocNative = Pointer<Uint8> Function(
  Uint32 uFlags,
  UintPtr uBytes,
);
typedef _LocalAllocDart = Pointer<Uint8> Function(int uFlags, int uBytes);

typedef _LocalFreeNative = Pointer<Uint8> Function(Pointer<Uint8> hMem);
typedef _LocalFreeDart = Pointer<Uint8> Function(Pointer<Uint8> hMem);

/// Windows 混合架构（P-Core + E-Core）CPU 亲和性工具。
///
/// 在 Intel 12 代及以后（如 Core 5 210H）等大小核处理器上，将当前进程锁定到
/// 最高能效等级的物理大核（P-Core），避免 ONNX Runtime 线程被调度到 E-Core
/// 引发同步拖慢与音频卡顿。
class WindowsCpuAffinity {
  WindowsCpuAffinity._();

  static const int _lptr = 0x0040;

  /// 尝试将当前进程锁定到 Windows 性能大核（P-Core）。
  ///
  /// 非 Windows 平台、非混合架构 CPU（所有核心 EfficiencyClass 相同）或
  /// 系统调用失败时静默跳过，返回 false。
  static bool lockToPerformanceCores() {
    if (kIsWeb || !Platform.isWindows) return false;

    try {
      final DynamicLibrary kernel32 = DynamicLibrary.open('kernel32.dll');
      final _GetCurrentProcessDart getCurrentProcess = kernel32
          .lookupFunction<_GetCurrentProcessNative, _GetCurrentProcessDart>(
        'GetCurrentProcess',
      );
      final _GetSystemCpuSetInformationDart getCpuSetInfo =
          kernel32.lookupFunction<_GetSystemCpuSetInformationNative,
              _GetSystemCpuSetInformationDart>(
        'GetSystemCpuSetInformation',
      );
      final _SetProcessAffinityMaskDart setAffinity = kernel32.lookupFunction<
          _SetProcessAffinityMaskNative, _SetProcessAffinityMaskDart>(
        'SetProcessAffinityMask',
      );
      final _LocalAllocDart localAlloc =
          kernel32.lookupFunction<_LocalAllocNative, _LocalAllocDart>(
        'LocalAlloc',
      );
      final _LocalFreeDart localFree =
          kernel32.lookupFunction<_LocalFreeNative, _LocalFreeDart>(
        'LocalFree',
      );

      final int hProcess = getCurrentProcess();
      final Pointer<Uint32> lenPtr = localAlloc(_lptr, 4).cast<Uint32>();
      try {
        // 第一次调用获取所需缓冲区大小。
        getCpuSetInfo(nullptr, 0, lenPtr, hProcess, 0);
        final int bufLen = lenPtr.value;
        if (bufLen <= 0) return false;

        final Pointer<Uint8> buf = localAlloc(_lptr, bufLen);
        try {
          final int ok = getCpuSetInfo(buf, bufLen, lenPtr, hProcess, 0);
          if (ok == 0) return false;

          final int actualLen = lenPtr.value;
          int offset = 0;
          int minEff = 255;
          int maxEff = 0;
          final List<({int group, int logicalIndex, int eff})> entries =
              <({int group, int logicalIndex, int eff})>[];

          while (offset + 20 <= actualLen) {
            final int size = buf.cast<Uint32>()[offset ~/ 4];
            if (size <= 0 || offset + size > actualLen) break;
            final int type = buf.cast<Int32>()[(offset + 4) ~/ 4];
            if (type == 0) {
              final int group = buf[offset + 12] | (buf[offset + 13] << 8);
              final int logicalIndex = buf[offset + 14];
              final int eff = buf[offset + 18];
              if (group == 0 && logicalIndex < 64) {
                entries.add((
                  group: group,
                  logicalIndex: logicalIndex,
                  eff: eff,
                ));
                if (eff < minEff) minEff = eff;
                if (eff > maxEff) maxEff = eff;
              }
            }
            offset += size;
          }

          // 非混合架构（所有核心 EfficiencyClass 相同）无需锁定。
          if (entries.isEmpty || maxEff <= minEff) return false;

          int mask = 0;
          int pCoreLogicalCount = 0;
          for (final entry in entries) {
            if (entry.eff == maxEff) {
              mask |= 1 << entry.logicalIndex;
              pCoreLogicalCount++;
            }
          }
          if (mask == 0) return false;

          final int setOk = setAffinity(hProcess, mask);
          if (setOk != 0) {
            debugPrint(
              '[CPU] 已锁定到 $pCoreLogicalCount 个大核逻辑处理器 '
              '(EfficiencyClass=$maxEff, mask=0x${mask.toRadixString(16)})',
            );
            return true;
          }
          return false;
        } finally {
          localFree(buf);
        }
      } finally {
        localFree(lenPtr.cast<Uint8>());
      }
    } catch (e) {
      debugPrint('[CPU] 锁定大核跳过: $e');
      return false;
    }
  }
}
