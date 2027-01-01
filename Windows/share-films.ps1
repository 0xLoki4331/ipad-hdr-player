# Shares one folder, read-only, with one account made for the iPad, on private networks only.
param([switch]$Undo)
$ErrorActionPreference = 'Stop'
$user = 'ipad'; $share = 'Films'; $rule = 'HDR Player films'

function Stop-Sharing {
    $old = Get-SmbShare -Name $share -ErrorAction SilentlyContinue
    if ($old) {
        if (Get-LocalUser $user -ErrorAction SilentlyContinue) { icacls $old.Path /remove:g $user /Q | Out-Null }
        Remove-SmbShare -Name $share -Force
    }
    Get-NetFirewallRule -DisplayName $rule -ErrorAction SilentlyContinue | Remove-NetFirewallRule
}

try {
    # A share or an account of that name that this script did not make is left alone.
    $known = Get-LocalUser $user -ErrorAction SilentlyContinue
    if ($known -and $known.Description -ne $rule) { throw "This PC already has an account called '$user'." }
    $other = Get-SmbShare -Name $share -ErrorAction SilentlyContinue
    if ($other -and $other.Description -ne $rule) { throw "This PC already shares a folder as '$share'." }

    if ($Undo) {
        Stop-Sharing
        if ($known) { Remove-LocalUser $user }
        Write-Host "`nThe folder is no longer shared, and the iPad's account is gone." -ForegroundColor Green
        return
    }

    Add-Type -AssemblyName System.Windows.Forms
    $picker = New-Object System.Windows.Forms.FolderBrowserDialog -Property @{ Description = 'Choose the folder with your films'; ShowNewFolderButton = $false }
    $top = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true }
    if ($picker.ShowDialog($top) -ne 'OK') { Write-Host 'Nothing was changed.'; return }
    $folder = $picker.SelectedPath
    if ($folder.TrimEnd('\') -eq $env:SystemDrive -or $folder -like "$env:SystemRoot*") { throw 'Choose a folder with films, not the Windows drive.' }

    $net = Get-NetConnectionProfile | Where-Object IPv4Connectivity -ne 'Disconnected' | Select-Object -First 1
    if (-not $net) { throw 'This PC is not on a network.' }

    Write-Host "This will:`n"
    Write-Host "  - share $folder, so that it can be read but not changed"
    Write-Host "  - make an account called '$user' that can only be used for this"
    Write-Host "  - treat the network '$($net.Name)' as private, and let devices on it reach shared folders`n"
    Write-Host "Only do this on your own Wi-Fi at home.`n" -ForegroundColor Yellow
    if ((Read-Host "Type yes to go on") -ne 'yes') { Write-Host 'Nothing was changed.'; return }
    Write-Host "`nMake up a password for the iPad. Do not use your Windows password. It stays invisible as you type."
    do { $password = Read-Host 'Password, 8 letters or more' -AsSecureString } while ($password.Length -lt 8)

    Stop-Sharing
    if ($known) { Set-LocalUser $user -Password $password }
    else { New-LocalUser $user -Password $password -Description $rule -PasswordNeverExpires -UserMayNotChangePassword | Out-Null }
    icacls $folder /grant "${user}:(OI)(CI)RX" /Q | Out-Null   # fails on a drive without permissions, where everyone may read
    New-SmbShare -Name $share -Path $folder -ReadAccess "$env:COMPUTERNAME\$user" -Description $rule | Out-Null
    if ($net.NetworkCategory -eq 'Public') { Set-NetConnectionProfile -InterfaceIndex $net.InterfaceIndex -NetworkCategory Private }
    New-NetFirewallRule -DisplayName $rule -Direction Inbound -Action Allow -Protocol TCP -LocalPort 445 -Profile Private -RemoteAddress LocalSubnet | Out-Null

    $address = (Get-NetIPAddress -InterfaceIndex $net.InterfaceIndex -AddressFamily IPv4 | Select-Object -First 1).IPAddress
    Write-Host "`nDone. Tap the laptop button in HDR Player and enter:`n" -ForegroundColor Green
    Write-Host "  Address:    $address`n  User name:  $user`n  Password:   the one you just made up"
} catch { Write-Host "`nThat did not work: $_" -ForegroundColor Red }
finally { Read-Host "`nPress Enter to close" | Out-Null }
