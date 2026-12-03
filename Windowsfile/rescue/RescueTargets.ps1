function Get-ApplicationDataDirectory {
    param([Parameter(Mandatory = $true)][string]$ScriptDirectory)

    $parent = Split-Path -Path $ScriptDirectory -Parent
    foreach ($candidate in @((Join-Path $parent 'data'), (Join-Path $ScriptDirectory 'data'))) {
        if (Test-Path -LiteralPath $candidate -PathType Container) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }

    return $null
}

function Read-RemoteConfiguration {
    param([Parameter(Mandatory = $true)][string]$Path)

    $json = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    $port = 22
    if ($null -ne $json.port -and "$($json.port)" -ne '') {
        $parsedPort = 0
        if (-not [int]::TryParse("$($json.port)", [ref]$parsedPort) -or $parsedPort -lt 1 -or $parsedPort -gt 65535) {
            throw 'remote.json 中的 SSH 端口无效。'
        }
        $port = $parsedPort
    }

    return [pscustomobject]@{
        Host  = [string]$json.host
        Hosts = [string]$json.hosts
        User  = [string]$json.user
        Port  = $port
    }
}

function Get-ConfiguredRemoteHosts {
    param([Parameter(Mandatory = $true)]$Configuration)

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($hostName in (($Configuration.Hosts + ',' + $Configuration.Host) -split '[,;\s]+')) {
        $candidate = $hostName.Trim()
        if (-not $candidate -or -not (Test-RescueHost $candidate)) { continue }
        if ($seen.Add($candidate)) { $candidate }
    }
}

function Test-RescueHost {
    param([Parameter(Mandatory = $true)][string]$HostName)

    $address = $null
    if ([System.Net.IPAddress]::TryParse($HostName, [ref]$address)) {
        return $address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork
    }

    return $HostName.Length -le 253 -and $HostName -match '^(?=.{1,253}$)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)(?:\.(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?))*\.?$'
}

function Get-RescueCandidates {
    param(
        [Parameter(Mandatory = $true)]$Configuration,
        [string[]]$Gateways = @(),
        [string[]]$Neighbors = @(),
        [string[]]$LocalAddresses = @()
    )

    $local = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($address in $LocalAddresses) {
        $parsed = $null
        if ([System.Net.IPAddress]::TryParse($address, [ref]$parsed) -and
            $parsed.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
            [void]$local.Add($parsed.ToString())
        }
    }

    $candidates = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $add = {
        param([string]$Value)
        $candidate = $Value.Trim()
        if (-not $candidate -or -not (Test-RescueHost $candidate) -or $local.Contains($candidate)) { return }
        if ($candidates.Count -ge 12 -or -not $seen.Add($candidate)) { return }
        $candidates.Add($candidate)
    }

    foreach ($candidate in (Get-ConfiguredRemoteHosts $Configuration)) { & $add $candidate }
    foreach ($gateway in $Gateways) {
        $parsed = $null
        if ([System.Net.IPAddress]::TryParse($gateway, [ref]$parsed) -and
            $parsed.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and
            $parsed.ToString() -ne '0.0.0.0') {
            & $add $parsed.ToString()
        }
    }

    foreach ($neighbor in $Neighbors) {
        $parsed = $null
        if (-not [System.Net.IPAddress]::TryParse($neighbor, [ref]$parsed) -or
            $parsed.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) { continue }
        $ip = $parsed.ToString()
        if ($ip.EndsWith('.0') -or $ip.EndsWith('.255') -or
            $ip.StartsWith('224.') -or $ip.StartsWith('239.') -or $ip.StartsWith('255.') -or
            $ip -eq '127.0.0.1') { continue }
        & $add $ip
    }

    foreach ($address in $LocalAddresses) {
        $octets = $address.Split('.')
        if ($octets.Count -eq 4) { & $add "$($octets[0]).$($octets[1]).$($octets[2]).1" }
    }

    return $candidates.ToArray()
}

function Get-LocalIPv4Addresses {
    $upAdapters = @(Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' })
    $interfaceIndexes = @($upAdapters | Select-Object -ExpandProperty InterfaceIndex)
    return @(
        Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop |
            Where-Object { $interfaceIndexes -contains $_.InterfaceIndex -and $_.IPAddress -ne '127.0.0.1' } |
            Select-Object -ExpandProperty IPAddress -Unique
    )
}

function Get-DefaultGatewayAddresses {
    return @(
        Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
            Sort-Object RouteMetric |
            Select-Object -ExpandProperty NextHop -Unique
    )
}

function Get-NeighborAddresses {
    $output = & arp.exe -a 2>$null
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace(($output -join "`n"))) { return @() }

    $addresses = [System.Collections.Generic.List[string]]::new()
    foreach ($match in [regex]::Matches(($output -join "`n"), '(?m)(\d{1,3}(?:\.\d{1,3}){3})\s+(?:[0-9a-fA-F]{2}[-:]){5}[0-9a-fA-F]{2}')) {
        $addresses.Add($match.Groups[1].Value)
    }
    return $addresses.ToArray()
}

function Get-CampusProbeUrl {
    param([Parameter(Mandatory = $true)][string]$DataDirectory)

    $default = 'http://connect.rom.miui.com/generate_204'
    $path = Join-Path $DataDirectory 'campus.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $default }

    try {
        $settings = Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        $value = [string]$settings.ProbeUrl
        $uri = $null
        if ([uri]::TryCreate($value, [System.UriKind]::Absolute, [ref]$uri) -and
            $uri.Scheme -in @('http', 'https') -and -not $uri.UserInfo -and -not $value.Contains("'")) {
            return $uri.AbsoluteUri
        }
    }
    catch { }

    return $default
}
