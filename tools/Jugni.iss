#define Bundle "..\build\windows\x64\runner\Release"
#define Version GetVersionNumbersString(Bundle + "\jugni.exe")
[Setup]
AppId=ShivohamLabs.Jugni
AppName=Jugni
AppVersion={#Version}
AppPublisher=Shivoham Labs
AppPublisherURL=https://shivoham-lab.vercel.app/
DefaultDirName={localappdata}\Programs\Jugni
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
DisableWelcomePage=yes
DisableDirPage=auto
DisableReadyPage=yes
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\jugni.exe
OutputDir=..\build
OutputBaseFilename=Jugni-Setup-x64
Compression=lzma2/fast
SolidCompression=yes
WizardStyle=modern
AppMutex=Local\JugniInteractivePlayer
CloseApplications=no

[Files]
Source: "{#Bundle}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: "Jugni.md,.jugni-update-*,unins*.exe,unins*.dat"

[Tasks]
Name: "startmenu"; Description: "Add Jugni to the Start menu"
Name: "desktop"; Description: "Create a desktop shortcut"

[Icons]
Name: "{userprograms}\Jugni"; Filename: "{app}\jugni.exe"; WorkingDir: "{app}"; Tasks: startmenu
Name: "{userdesktop}\Jugni"; Filename: "{app}\jugni.exe"; WorkingDir: "{app}"; Tasks: desktop

[Run]
Filename: "{app}\jugni.exe"; WorkingDir: "{app}"; Description: "Launch Jugni"; Flags: nowait postinstall skipifsilent

