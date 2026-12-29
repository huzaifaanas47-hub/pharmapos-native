#define AppVersion "3.4.1"

[Setup]
AppId={{8F3C6A52-7B1E-4C9D-9A40-5E2D1B7C4A11}
AppName=PharmaPOS
AppVersion={#AppVersion}
DefaultDirName={autopf}\PharmaPOS
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..
OutputBaseFilename=PharmaPOS-Setup
UninstallDisplayIcon={app}\pharmapos_native.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion
Source: "vc_redist.x64.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall

[Icons]
Name: "{autodesktop}\PharmaPOS"; Filename: "{app}\pharmapos_native.exe"
Name: "{autoprograms}\PharmaPOS"; Filename: "{app}\pharmapos_native.exe"

[Run]
Filename: "{tmp}\vc_redist.x64.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Installing Microsoft Visual C++ files..."; Flags: waituntilterminated
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""PharmaPOS phone scanner"""; Flags: runhidden
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall add rule name=""PharmaPOS phone scanner"" dir=in action=allow protocol=TCP localport=8765 remoteip=localsubnet program=""{app}\pharmapos_native.exe"""; Flags: runhidden
Filename: "{app}\pharmapos_native.exe"; Description: "Start PharmaPOS"; Flags: nowait postinstall skipifsilent runasoriginaluser

[UninstallRun]
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""PharmaPOS phone scanner"""; Flags: runhidden; RunOnceId: "firewall"
