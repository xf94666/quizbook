# ADR 0002：Windows 构建关闭 MSBuild 文件跟踪，避免链接器卡死

- 状态：Accepted
- 日期：2027-01-01
- 提交：`f353449`

## 背景

Windows release 构建曾在 CMake 配置阶段长时间卡在 MSVC `link.exe` 测试程序。排查发现 MSBuild FileTracker 注入 `link.exe`，循环读取 `GDI32.LIB / OLE32.LIB / COMDLG32.LIB`，`link.read.*.tlog` 膨胀到约 23,980,478 字节（数万组重复路径），导致构建等待约 18 分钟无进展。

## 决定

在 `flutter_app/windows/CMakeLists.txt` 的 `project()` 之前设置：

```cmake
set(CMAKE_VS_GLOBALS "TrackFileAccess=false")
list(APPEND CMAKE_TRY_COMPILE_PLATFORM_VARIABLES CMAKE_VS_GLOBALS)
```

## 考虑过的替代方案

- 继续等待或反复重跑：无法消除 tlog 膨胀根因，不采用。
- 升级 Visual Studio / 重装 SDK：成本高且不确定，不采用。

## 后果

- 清空 build 后 `flutter build windows --release` 约 93.5 秒成功，生成 exe 元数据 ProductName/FileDescription=`SlipBook`，CompanyName=`com.slipbook`。
- 该构建不再生成 MSBuild 文件跟踪 tlog；以后若需要文件跟踪诊断，请临时覆盖而不删除此设置。
- 修改 `flutter_app/windows/CMakeLists.txt` 时不要移除这两行，否则可能复现链接器卡死。
