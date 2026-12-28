param([string]$Exe,[string]$Root)
$ErrorActionPreference = 'Stop'
if (!$Exe -or !(Test-Path -LiteralPath $Exe -PathType Leaf)) { throw 'Supply a trusted locally built setup executable.' }
$Exe = (Resolve-Path -LiteralPath $Exe).Path
if (!$Root -or ![IO.Path]::IsPathRooted($Root)) { throw 'Specify a new absolute wizard test directory.' }
[Console]::OutputEncoding=[Text.Encoding]::UTF8
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase,System.Windows.Forms
if (Test-Path -LiteralPath $Root) {throw 'UI test root must be new'}
$assembly=[Reflection.Assembly]::LoadFrom($Exe)
$wizardType=$assembly.GetType('Wizard',$true)
$app=[Windows.Application]::new()
$wizard=[Activator]::CreateInstance($wizardType)
$window=$wizard.View
$names=@('App','Transfer','Files','VM')
foreach ($i in 0..3) { $window.FindName("Path$i").Text=Join-Path $Root $names[$i] }
$window.FindName("Shortcut").IsChecked=$false
$window.Content.Measure([Windows.Size]::new(642,1500))
$window.Content.Arrange([Windows.Rect]::new(0,0,642,602))
$window.Content.UpdateLayout()
$frame=[Windows.Threading.DispatcherFrame]::new()
$timer=[Windows.Threading.DispatcherTimer]::new()
$timer.Interval=[TimeSpan]::FromMilliseconds(100)
$timer.Add_Tick({
    if ($window.FindName("Finish").Visibility -eq 'Visible' -or $deadline -lt [DateTime]::UtcNow) { $frame.Continue=$false }
})
$deadline=[DateTime]::UtcNow.AddSeconds(75)
$timer.Start()
$window.Dispatcher.BeginInvoke([action]{ $window.FindName("Next").RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent)) }) | Out-Null
[Windows.Threading.Dispatcher]::PushFrame($frame)
$timer.Stop()
if ($window.FindName("Finish").Visibility -ne 'Visible' -or !(Test-Path -LiteralPath "$Root\App\Claude C++.exe")) {throw 'installation not completed'}
Write-Output ('PASS WPF button ' + $window.FindName("TitleText").Text + ' / ' + $window.FindName("Next").Content)
Write-Output ('PASS ' + $window.FindName("Status").Text)
if ($window.FindName("Percent").Text -ne '100%') { throw 'unexpected progress' }
if ([IO.File]::ReadAllText("$Root\App\Profile\download-save-folder.txt") -ne "$Root\Files") { throw 'bad file directory' }
if(!(Test-Path "$Root\Transfer\Downloads") -or !(Test-Path "$Root\VM\state")) {throw 'missing folders'}
Write-Output 'PASS all four folders'
$window.Close()
$app.Shutdown()
