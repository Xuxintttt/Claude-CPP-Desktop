param([string]$Exe,[string]$Output,[string]$AppRoot,[string]$FilesRoot)
$ErrorActionPreference = 'Stop'
if (!$Exe -or !(Test-Path -LiteralPath $Exe -PathType Leaf)) { throw 'Supply a trusted locally built setup executable.' }
$Exe = (Resolve-Path -LiteralPath $Exe).Path
if (!$Output -or ![IO.Path]::IsPathRooted($Output) -or (Test-Path -LiteralPath $Output)) { throw 'Specify a new absolute output directory.' }
if ([bool]$AppRoot -ne [bool]$FilesRoot) { throw 'Supply both test roots or neither.' }
if ($AppRoot -and (![IO.Path]::IsPathRooted($AppRoot) -or ![IO.Path]::IsPathRooted($FilesRoot))) { throw 'Use absolute test roots.' }
New-Item -ItemType Directory -Path $Output -ErrorAction Stop | Out-Null
[Console]::OutputEncoding=[Text.Encoding]::UTF8
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase,System.Windows.Forms
$assembly=[Reflection.Assembly]::LoadFrom($Exe)
$wizardType=$assembly.GetType('Wizard',$true)
$wizard=[Activator]::CreateInstance($wizardType)
$window=$wizard.View
function Export-Screen([string]$name) {
    $view=$window.Content
    $width=642
    if ($null -eq $view.Background) { $view.Background=$window.Background }
    $view.Measure([Windows.Size]::new($width,1500))
    $height=[int][Math]::Ceiling($view.DesiredSize.Height)
    $view.Arrange([Windows.Rect]::new(0,0,$width,$height))
    $view.UpdateLayout()
    $bitmap=New-Object Windows.Media.Imaging.RenderTargetBitmap ($width*2),($height*2),192,192,([Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($view)
    $encoder=[Windows.Media.Imaging.PngBitmapEncoder]::new()
    $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $file=[IO.File]::Open((Join-Path $Output $name),[IO.FileMode]::CreateNew)
    try { $encoder.Save($file) } finally { $file.Dispose() }
    Write-Output "PASS $name $width x $height DIP"
}
Export-Screen 'install.png'
$drive=$window.FindName("Drive")
if ($drive.Items.Count -gt 1) {
    foreach ($index in 0,1) {
        $drive.SelectedIndex=$index
        $disk=$drive.SelectedItem.Tag
        foreach ($i in 0..3) { if (!$window.FindName("Path"+$i).Text.StartsWith($disk)) { throw 'drive change failed' } }
    }
    Write-Output 'PASS individual drive changes'
}
if (!$AppRoot) { return }
if ([IO.Directory]::Exists($AppRoot) -or [IO.Directory]::Exists($FilesRoot)) { throw 'Refusing existing test paths' }
$lt=$assembly.GetType('Locations',$true)
$setup=$assembly.GetType('Setup',$true)
$init=$lt.GetConstructors()[0]
$paths=[string[]]@("$AppRoot\应用","$FilesRoot\传输","$FilesRoot\我的 Files","$AppRoot\VM 空间")
foreach ($test in @(@(0,($AppRoot+'\'+('a'*55))),@(1,($FilesRoot+'\has spaces')),@(1,$paths[0]),@(3,($paths[1]+'\nested')),@(0,'C:\'),@(1,'C:\foo\..\foo'),@(2,'\\server\share'),@(1,"$FilesRoot\CON"))) {
    $bad=$paths.Clone()
    $bad[$test[0]]=$test[1]
    $rejected=$false
    try { $null=$init.Invoke([object[]](,$bad)) } catch { $rejected=$true; Write-Output ('PASS rejected ' + $bad[$test[0]] + '  ' + $_.Exception.GetBaseException().Message.Split([char]10)[0]) }
    if (!$rejected) { throw 'bad argument accepted' }
}
[void][IO.Directory]::CreateDirectory($paths[2])
[IO.File]::WriteAllText(($paths[2]+'\original.txt'),'kept')
$loc=$init.Invoke([object[]](,$paths))
$action=[Action[int,string]]{param($n,$text) if ($n % 10 -eq 0 -or $n -ge 88) { [Console]::WriteLine("$n  $text") }}
$setup.GetMethod('Install').Invoke($null,[object[]]@($loc,$action))
if ([IO.File]::ReadAllText(($paths[2]+'\original.txt')) -ne 'kept') { throw 'lost previous file' }
if ([IO.File]::ReadAllText(($paths[0]+'\Profile\download-save-folder.txt')) -ne $paths[2]) { throw 'wrong default save' }
if (![IO.Directory]::Exists(($paths[1]+'\Downloads'))) { throw 'missing Downloads' }
Write-Output 'PASS installation and paths'
$rejected=$false
try { $null=$init.Invoke([object[]](,$paths)) } catch { $rejected=$true }
if (!$rejected) { throw 'reinstall without guard' }
Write-Output 'PASS refused existing installation'
$fakeDesktop="$FilesRoot\desktop"
[void][IO.Directory]::CreateDirectory($fakeDesktop)
[IO.File]::WriteAllText("$fakeDesktop\Claude C++.lnk",'previous')
$name=$setup.GetMethod('Shortcut').Invoke($null,[object[]]@($loc,$fakeDesktop))
$shortcut=(New-Object -ComObject WScript.Shell).CreateShortcut("$fakeDesktop\$name.lnk")
if ($shortcut.TargetPath -ne $loc.Launcher -or $shortcut.WorkingDirectory -ne $loc.App -or [IO.File]::ReadAllText("$fakeDesktop\Claude C++.lnk") -ne 'previous') { throw 'shortcut failed' }
Write-Output "PASS $name shortcut kept old shortcut and targets launcher"
$wizardType.GetMethod('SetBusy',[Reflection.BindingFlags]'Instance,NonPublic').Invoke($wizard,@($true))
$wizardType.GetMethod('Complete',[Reflection.BindingFlags]'Instance,NonPublic').Invoke($wizard,@($loc,"已创建桌面快捷方式 「$name」。"))
Export-Screen 'finish.png'
Write-Output 'PASS complete'
