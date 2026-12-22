using namespace System.Windows.Automation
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
