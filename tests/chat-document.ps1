using namespace System.Windows.Automation

function Wait-ChatDocuments([hashtable]$Windows) {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    do {
        $missing = @($Windows.Keys | Where-Object { !(Get-ChatDocumentId $Windows[$_]) })
        if (!$missing.Count) { return }
        Start-Sleep -Milliseconds 250
    } while ($timer.Elapsed.TotalSeconds -lt 45)
    foreach ($key in $missing) {
        try {
            $root = [AutomationElement]::FromHandle($Windows[$key])
            $docs = $root.FindAll([TreeScope]::Descendants,[PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Document))
            $named = @($docs | Where-Object { $_.Current.Name -match 'ChatGPT' }).Count
            Write-Host "::error::$key documents=$($docs.Count) ChatGPT=$named"
        } catch { Write-Host "::error::$key UI Automation unavailable" }
    }
    throw "ChatGPT document unavailable before Reload in $($missing -join ', ')"
}

function Get-ChatDocumentId([IntPtr]$Window) {
    try {
        $root = [AutomationElement]::FromHandle($Window)
        $documentType = [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Document)
        $doc = $root.FindFirst([TreeScope]::Descendants,$documentType)
        if ($doc -and $doc.Current.Name -match 'ChatGPT' -and
            $doc.FindFirst([TreeScope]::Descendants,[PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Button))) {
            return ($doc.GetRuntimeId() -join '.')
        }
    } catch [ElementNotAvailableException] { return $null }
}
