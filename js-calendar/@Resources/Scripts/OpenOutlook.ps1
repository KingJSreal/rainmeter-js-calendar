param(
    [ValidateRange(0,3)][int]$Mode,
    [ValidatePattern('^\d{4}/\d{1,2}/\d{1,2}$')][string]$Day
)

$ErrorActionPreference = 'Stop'
if ($Mode -in 0,1) {
    try {
        if (Get-AppxPackage -Name Microsoft.OutlookForWindows) {
            Start-Process 'ms-outlook:launch:calendar'
            return
        }
    } catch { Write-Warning $_ }
}
if ($Mode -in 0,2) {
    $prefs = 'HKCU:\Software\Microsoft\Office\16.0\Outlook\Preferences'
    if ($Mode -eq 2 -and (Get-ItemPropertyValue $prefs UseNewOutlook -ErrorAction SilentlyContinue) -eq 1) {
        Add-Type -AssemblyName PresentationFramework
        [System.Windows.MessageBox]::Show('현재 클래식 실행 요청이 새 Outlook으로 전환됩니다. 새 Outlook에서 클래식 Outlook으로 전환한 뒤 다시 시도해 주세요.', 'js-calendar')
        return
    }
    try {
        $path = 'Software\Microsoft\Windows\CurrentVersion\App Paths\OUTLOOK.EXE'
        foreach ($root in 'HKCU:', 'HKLM:') {
            $exe = (Get-ItemProperty "$root\$path" -ErrorAction SilentlyContinue).'(default)'
            if ($exe -and (Test-Path -LiteralPath $exe -PathType Leaf)) {
                Start-Process -FilePath $exe -ArgumentList '/select outlook:calendar'
                return
            }
        }
    } catch { Write-Warning $_ }
}
if ($Mode -in 0,3) {
    Start-Process "https://outlook.office.com/calendar/view/day/$Day"
} else {
    Add-Type -AssemblyName PresentationFramework
    [System.Windows.MessageBox]::Show('선택한 Outlook을 열 수 없습니다. 설치 상태와 고급 설정을 확인해 주세요.', 'js-calendar')
}
