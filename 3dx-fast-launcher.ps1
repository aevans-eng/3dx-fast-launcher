[CmdletBinding()]
param(
    [ValidateSet('gui', 'status', 'reset-cache', 'part', 'assembly', 'shape', 'freestyle', 'export-demo-screenshot')]
    [string]$Action = 'gui',
    [switch]$Clean,
    [switch]$DryRun,
    [string]$OutputPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$KnownProcesses = @(
    '3DEXPERIENCE',
    '3DSSplashScreen',
    '3DEXPERIENCELauncher',
    '3DEXPERIENCELauncherBackbone',
    '3DEXPERIENCELauncherSysTray'
)

$WorkbenchMap = [ordered]@{
    part      = 'PrtCfg'
    assembly  = 'Assembly'
    shape     = 'CATShapeDesignWorkbench'
    freestyle = 'FsDWorkbench'
}

function Get-3DXPaths {
    $localAppData = [Environment]::GetFolderPath('LocalApplicationData')
    if ([string]::IsNullOrWhiteSpace($localAppData)) {
        throw 'Could not resolve the LocalApplicationData path for this user.'
    }

    $catTemp = Join-Path $localAppData 'DassaultSystemes\CATTemp'
    return [pscustomobject]@{
        CatTemp = $catTemp
        SessionLog = Join-Path $catTemp 'DSYSysIRManager\.Control\3DEXPERIENCE_Session.log'
    }
}

function Get-ConfigOverride {
    $configPath = Join-Path $PSScriptRoot '3dx-fast-launcher.config.json'
    if (-not (Test-Path -LiteralPath $configPath)) {
        return $null
    }

    $config = Get-Content -Path $configPath -Raw | ConvertFrom-Json
    if ([string]::IsNullOrWhiteSpace([string]$config.TargetPath) -or [string]::IsNullOrWhiteSpace([string]$config.TemplateArgs)) {
        throw "Config file is missing TargetPath or TemplateArgs: $configPath"
    }

    return [pscustomobject]@{
        ShortcutPath = $configPath
        TargetPath = [string]$config.TargetPath
        TemplateArgs = [string]$config.TemplateArgs
    }
}

function Get-ShortcutCandidates {
    $searchRoots = @(
        [Environment]::GetFolderPath('Desktop'),
        'C:\ProgramData\Microsoft\Windows\Start Menu\Programs'
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and (Test-Path -LiteralPath $_) }

    $links = foreach ($root in $searchRoots) {
        Get-ChildItem -Path $root -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue
    }

    $ranked = $links |
        Where-Object { $_.Name -match '3DEXPERIENCE|Part Design|Assembly Design|Shape Design' } |
        Sort-Object @{
            Expression = {
                if ($_.Name -match '^Part Design') { 0 }
                elseif ($_.Name -match '^Assembly Design') { 1 }
                elseif ($_.Name -match '^Shape Design') { 2 }
                elseif ($_.Name -match '^3DEXPERIENCE') { 3 }
                else { 9 }
            }
        }, FullName

    return @($ranked.FullName | Select-Object -Unique)
}

function Get-ShortcutLaunchConfig {
    $override = Get-ConfigOverride
    if ($override) {
        return $override
    }

    $shortcutCandidates = Get-ShortcutCandidates

    foreach ($shortcutPath in $shortcutCandidates) {
        if (-not (Test-Path -LiteralPath $shortcutPath)) {
            continue
        }

        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($shortcutPath)
        if ([string]::IsNullOrWhiteSpace($shortcut.TargetPath) -or [string]::IsNullOrWhiteSpace($shortcut.Arguments)) {
            continue
        }

        if ($shortcut.Arguments -notmatch '-object\s+"(?<objectArgs>.+)"\s+-nowindow') {
            continue
        }

        $objectArgs = $Matches.objectArgs
        $templateArgs = $objectArgs -replace '-workbench\s+\S+', '-workbench {WORKBENCH}'

        return [pscustomobject]@{
            ShortcutPath = $shortcutPath
            TargetPath = $shortcut.TargetPath
            TemplateArgs = $templateArgs
        }
    }

    throw 'Could not find a valid 3DEXPERIENCE launch shortcut. Create an official Part Design shortcut first, or add 3dx-fast-launcher.config.json next to this script.'
}

function New-BackupRoot {
    $catTemp = (Get-3DXPaths).CatTemp
    $timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $backupRoot = Join-Path $catTemp ("codex_3dx_backup_" + $timestamp)
    if (-not $DryRun) {
        New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null
    }
    return $backupRoot
}

function Stop-3DXProcesses {
    $running = Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -in $KnownProcesses }
    if (-not $running) {
        return @()
    }

    if (-not $DryRun) {
        $running | Stop-Process -Force
        Start-Sleep -Seconds 1
    }

    return @($running.ProcessName)
}

function Move-IfExists {
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [Parameter(Mandatory)]
        [string]$DestinationRoot
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return $null
    }

    $leaf = Split-Path -Leaf $Path
    $destination = Join-Path $DestinationRoot $leaf
    if (-not $DryRun) {
        Move-Item -LiteralPath $Path -Destination $destination
    }

    return $destination
}

function Reset-3DXState {
    $catTemp = (Get-3DXPaths).CatTemp
    $backupRoot = New-BackupRoot
    $stopped = Stop-3DXProcesses
    $moved = @()

    foreach ($relativePath in @(
        'WebCache_428',
        'AFRWebCacheDataFromServer_428'
    )) {
        $movedPath = Move-IfExists -Path (Join-Path $catTemp $relativePath) -DestinationRoot $backupRoot
        if ($movedPath) {
            $moved += $movedPath
        }
    }

    $environmentHints = Get-ChildItem -LiteralPath $catTemp -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like 'SessionInfoFile_*' }

    foreach ($hint in $environmentHints) {
        $movedPath = Move-IfExists -Path $hint.FullName -DestinationRoot $backupRoot
        if ($movedPath) {
            $moved += $movedPath
        }
    }

    return [pscustomobject]@{
        BackupRoot = $backupRoot
        StoppedProcesses = $stopped
        MovedItems = $moved
    }
}

function Get-3DXStatus {
    $sessionLog = (Get-3DXPaths).SessionLog
    $running = Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -in $KnownProcesses } |
        Select-Object ProcessName, Id, MainWindowTitle, StartTime

    $recent = @()
    if (Test-Path -LiteralPath $sessionLog) {
        $recent = Get-Content -Path $sessionLog -Tail 5
    }

    return [pscustomobject]@{
        Running = @($running)
        RecentSessions = @($recent)
    }
}

function Get-DemoStatusText {
    return @(
        '3DEXPERIENCE status'
        ''
        'Running processes:'
        '  3DEXPERIENCE 3DEXPERIENCE Platform'
        ''
        'Recent session log entries:'
        '  Last launch: direct Part Design startup succeeded'
        '  Recovery mode: cache reset available from this launcher'
    ) -join [Environment]::NewLine
}

function Format-StatusText {
    param(
        [Parameter(Mandatory)]
        [psobject]$Status
    )

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('3DEXPERIENCE status')
    $lines.Add('')

    if (@($Status.Running).Count -gt 0) {
        $lines.Add('Running processes:')
        foreach ($proc in @($Status.Running)) {
            $title = if ([string]::IsNullOrWhiteSpace([string]$proc.MainWindowTitle)) { '(no window title)' } else { [string]$proc.MainWindowTitle }
            $lines.Add("  $($proc.ProcessName) [$($proc.Id)] $title")
        }
    }
    else {
        $lines.Add('Running processes: none')
    }

    $lines.Add('')
    $lines.Add('Recent session log entries:')
    if (@($Status.RecentSessions).Count -gt 0) {
        foreach ($entry in @($Status.RecentSessions)) {
            $lines.Add("  $entry")
        }
    }
    else {
        $lines.Add('  none')
    }

    return ($lines -join [Environment]::NewLine)
}

function Start-3DXWorkbench {
    param(
        [Parameter(Mandatory)]
        [string]$WorkbenchId
    )

    $config = Get-ShortcutLaunchConfig
    $objectArgs = $config.TemplateArgs.Replace('{WORKBENCH}', $WorkbenchId)
    $argumentLine = "-run 3DEXPERIENCE.exe -object `"$objectArgs`" -nowindow"

    if ($DryRun) {
        return [pscustomobject]@{
            TargetPath = $config.TargetPath
            ArgumentList = $argumentLine
        }
    }

    Start-Process -FilePath $config.TargetPath -ArgumentList $argumentLine | Out-Null
    return [pscustomobject]@{
        TargetPath = $config.TargetPath
        ArgumentList = $argumentLine
    }
}

function Invoke-LauncherAction {
    param(
        [Parameter(Mandatory)]
        [string]$RequestedAction
    )

    switch ($RequestedAction) {
        'status' {
            return Format-StatusText -Status (Get-3DXStatus)
        }
        'reset-cache' {
            $reset = Reset-3DXState
            $stoppedText = if (@($reset.StoppedProcesses).Count -gt 0) {
                [string]::Join(', ', @($reset.StoppedProcesses))
            }
            else {
                'none'
            }
            $lines = @(
                "Backed up local state to: $($reset.BackupRoot)",
                "Stopped: $stoppedText",
                'Moved items:'
            )
            if (@($reset.MovedItems).Count -eq 0) {
                $lines += '  none'
            }
            else {
                $lines += @($reset.MovedItems) | ForEach-Object { "  $_" }
            }
            return ($lines -join [Environment]::NewLine)
        }
        'part' {
            if ($Clean) {
                [void](Reset-3DXState)
            }
            $result = Start-3DXWorkbench -WorkbenchId $WorkbenchMap.part
            if ($DryRun) {
                return ($result | Format-List | Out-String).Trim()
            }
            return "Started Part Design via $($result.TargetPath)"
        }
        'assembly' {
            if ($Clean) {
                [void](Reset-3DXState)
            }
            $result = Start-3DXWorkbench -WorkbenchId $WorkbenchMap.assembly
            if ($DryRun) {
                return ($result | Format-List | Out-String).Trim()
            }
            return "Started Assembly Design via $($result.TargetPath)"
        }
        'shape' {
            if ($Clean) {
                [void](Reset-3DXState)
            }
            $result = Start-3DXWorkbench -WorkbenchId $WorkbenchMap.shape
            if ($DryRun) {
                return ($result | Format-List | Out-String).Trim()
            }
            return "Started Shape Design via $($result.TargetPath)"
        }
        'freestyle' {
            if ($Clean) {
                [void](Reset-3DXState)
            }
            $result = Start-3DXWorkbench -WorkbenchId $WorkbenchMap.freestyle
            if ($DryRun) {
                return ($result | Format-List | Out-String).Trim()
            }
            return "Started FreeStyle via $($result.TargetPath)"
        }
        default {
            throw "Unsupported action: $RequestedAction"
        }
    }
}

function New-LauncherForm {
    param(
        [Parameter(Mandatory)]
        [string]$InitialOutput,
        [switch]$StaticOnly
    )

    $form = New-Object System.Windows.Forms.Form
    $form.Text = '3DX Fast Launcher'
    $form.Size = New-Object System.Drawing.Size(760, 460)
    $form.StartPosition = 'CenterScreen'
    $form.TopMost = $true

    $title = New-Object System.Windows.Forms.Label
    $title.Text = '3DEXPERIENCE direct launcher'
    $title.Font = New-Object System.Drawing.Font('Segoe UI', 14, [System.Drawing.FontStyle]::Bold)
    $title.Location = New-Object System.Drawing.Point(16, 14)
    $title.AutoSize = $true
    $form.Controls.Add($title)

    $subtitle = New-Object System.Windows.Forms.Label
    $subtitle.Text = 'Bypass the normal shell and jump straight into the workbench you need.'
    $subtitle.Location = New-Object System.Drawing.Point(18, 44)
    $subtitle.AutoSize = $true
    $form.Controls.Add($subtitle)

    $cleanCheckbox = New-Object System.Windows.Forms.CheckBox
    $cleanCheckbox.Text = 'Clean cache before launch (recovery only)'
    $cleanCheckbox.Checked = $false
    $cleanCheckbox.Location = New-Object System.Drawing.Point(20, 76)
    $cleanCheckbox.AutoSize = $true
    $form.Controls.Add($cleanCheckbox)

    $output = New-Object System.Windows.Forms.TextBox
    $output.Location = New-Object System.Drawing.Point(20, 180)
    $output.Size = New-Object System.Drawing.Size(700, 220)
    $output.Multiline = $true
    $output.ReadOnly = $true
    $output.ScrollBars = 'Vertical'
    $output.Font = New-Object System.Drawing.Font('Consolas', 9)
    $form.Controls.Add($output)

    $setOutput = {
        param([string]$Text)
        $output.Text = $Text
    }

    $confirmReset = {
        $message = @(
            'This will close 3DEXPERIENCE and move local cache/session files into a timestamped backup.'
            ''
            'Project files are not touched.'
            ''
            'Continue?'
        ) -join [Environment]::NewLine

        return [System.Windows.Forms.MessageBox]::Show(
            $message,
            'Confirm 3DX Cache Reset',
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        ) -eq [System.Windows.Forms.DialogResult]::Yes
    }

    $buttonSpecs = @(
        @{ Text = 'Part Design'; Action = 'part'; X = 20; Y = 110 },
        @{ Text = 'Assembly'; Action = 'assembly'; X = 140; Y = 110 },
        @{ Text = 'Shape Design'; Action = 'shape'; X = 260; Y = 110 },
        @{ Text = 'FreeStyle'; Action = 'freestyle'; X = 380; Y = 110 },
        @{ Text = 'Reset Cache'; Action = 'reset-cache'; X = 500; Y = 110 },
        @{ Text = 'Status'; Action = 'status'; X = 620; Y = 110 }
    )

    foreach ($spec in $buttonSpecs) {
        $button = New-Object System.Windows.Forms.Button
        $button.Text = $spec.Text
        $button.Size = New-Object System.Drawing.Size(100, 40)
        $button.Location = New-Object System.Drawing.Point($spec.X, $spec.Y)
        if (-not $StaticOnly) {
            $button.Add_Click({
                try {
                    $originalClean = $script:Clean
                    if ($spec.Action -eq 'reset-cache') {
                        if (-not (& $confirmReset)) {
                            & $setOutput 'Reset cancelled.'
                            return
                        }
                    }
                    elseif ($spec.Action -ne 'status') {
                        $script:Clean = $cleanCheckbox.Checked
                        if ($script:Clean) {
                            if (-not (& $confirmReset)) {
                                & $setOutput 'Launch cancelled.'
                                $script:Clean = $originalClean
                                return
                            }
                        }
                    }
                    $result = Invoke-LauncherAction -RequestedAction $spec.Action
                    & $setOutput $result
                    $script:Clean = $originalClean
                }
                catch {
                    & $setOutput $_.Exception.Message
                }
            }.GetNewClosure())
        }
        $form.Controls.Add($button)
    }

    & $setOutput $InitialOutput

    return [pscustomobject]@{
        Form = $form
    }
}

function Show-LauncherGui {
    $ui = New-LauncherForm -InitialOutput (Invoke-LauncherAction -RequestedAction 'status')
    [void]$ui.Form.ShowDialog()
}

function Export-DemoScreenshot {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    $directory = Split-Path -Path $Path -Parent
    if (-not [string]::IsNullOrWhiteSpace($directory) -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    $ui = New-LauncherForm -InitialOutput (Get-DemoStatusText) -StaticOnly
    $ui.Form.TopMost = $false
    $ui.Form.Show()
    $ui.Form.Refresh()
    [System.Windows.Forms.Application]::DoEvents()
    Start-Sleep -Milliseconds 250

    try {
        $bitmap = New-Object System.Drawing.Bitmap $ui.Form.Width, $ui.Form.Height
        $bounds = New-Object System.Drawing.Rectangle 0, 0, $ui.Form.Width, $ui.Form.Height
        $ui.Form.DrawToBitmap($bitmap, $bounds)
        $bitmap.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    }
    finally {
        if ($bitmap) {
            $bitmap.Dispose()
        }
        $ui.Form.Close()
        $ui.Form.Dispose()
    }
}

if ($Action -eq 'gui') {
    Show-LauncherGui
}
elseif ($Action -eq 'export-demo-screenshot') {
    if ([string]::IsNullOrWhiteSpace($OutputPath)) {
        throw 'Provide -OutputPath when using -Action export-demo-screenshot.'
    }
    Export-DemoScreenshot -Path $OutputPath
}
else {
    $result = Invoke-LauncherAction -RequestedAction $Action
    Write-Output $result
}
