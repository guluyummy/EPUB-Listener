; ------------------------------------------------------------------
; 听书（epub_listener）Windows 安装包 — Inno Setup 6 脚本
; 编码：UTF-8 with BOM（防止中文界面乱码）
;
; 版本号由命令行传入：
;   ISCC.exe /DMyAppVersion=0.1.0 /DMyAppBuild=19 epub_listener.iss
; 默认值与 pubspec.yaml 的 version: 0.1.0+19 保持一致。
; ------------------------------------------------------------------

#ifndef MyAppVersion
  #define MyAppVersion "0.1.0"
#endif
#ifndef MyAppBuild
  #define MyAppBuild "19"
#endif

#define MyAppName "听书"
#define MyAppExeName "epub_listener.exe"
; 固定 GUID：v20/v21 覆盖升级时识别为同一应用，控制面板不会出现重复项
; 注意：ISPP 中字面大括号必须写成双大括号，否则会被当成 {常量} 解析
#define MyAppId "{{B8F4E2A1-7C3D-4E6B-9A52-1D8F0C7E9B34}}"

[Setup]
; ---- 身份与版本 ----
AppId={#MyAppId}
AppName={#MyAppName}
AppVersion={#MyAppVersion}.{#MyAppBuild}
AppVerName={#MyAppName} v{#MyAppVersion} (build {#MyAppBuild})
AppPublisher=epub_listener
AppPublisherURL=

; ---- 安装目录与权限 ----
; lowest = 不弹 UAC，发给家人/普通电脑安装更顺滑
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=commandline
DefaultDirName={localappdata}\Programs\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes

; ---- 输出 ----
OutputDir=output
OutputBaseFilename=听书-v{#MyAppVersion}-v{#MyAppBuild}-Setup
; x64compatible 是 Inno Setup 6.7+ 的推荐写法（x64 已废弃并会报警告）
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

; ---- 压缩 ----
; lzma2/fast + SolidCompression：360MB 模型文件兼顾速度与体积
Compression=lzma2/fast
SolidCompression=yes

; ---- 升级体验 ----
; 覆盖升级时若旧版正在运行，提示用户关闭而不是强行替换
CloseApplications=yes
CloseApplicationsFilter={#MyAppExeName}
RestartApplications=no
WizardStyle=modern
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName} v{#MyAppVersion}

[Languages]
; 官方 Inno Setup 6.7.3 不含简体中文，本文件与脚本同目录
Name: "cn"; MessagesFile: "ChineseSimplified.isl"

[Tasks]
; Inno Setup 的 Task 默认即为勾选状态，无需 Flags（checked 不是合法 flag）
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "其他快捷方式:"

[Files]
; 递归打包整个 Release 目录：data\、全部 dll、模型资源一个不漏
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Comment: "离线 EPUB 听书"
Name: "{autoprograms}\{#MyAppName}\卸载 {#MyAppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "立即运行 {#MyAppName}"; Flags: postinstall nowait skipifsilent

; ------------------------------------------------------------------
; 用户数据保护说明（重要，改动前请三思）：
;
; 书架、播放进度、已解压的 Kokoro / Matcha 模型保存在：
;   %APPDATA%\com.example\epub_listener\
;   %LOCALAPPDATA%\com.example\epub_listener\
;
; 本脚本**故意不写**任何针对上述目录的 [InstallDelete] / [UninstallDelete]
; 条目。Inno Setup 默认只删除 {app} 下的文件，因此：
;   - 覆盖升级：用户数据原样保留；
;   - 卸载：只删程序目录，书架和模型不会丢失，下次装回原样可用。
; ------------------------------------------------------------------
