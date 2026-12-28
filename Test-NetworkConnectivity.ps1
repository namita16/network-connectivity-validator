$ErrorActionPreference = "Stop"

# Read endpoint inventory from the same folder as this script
$endpoints = @(Import-Csv "$PSScriptRoot\endpoints.csv")
$results = @(foreach ($endpoint in $endpoints) {
    $dnsStatus = "FAIL"
    $tcpStatus = "NOT TESTED"
    $apiStatus = "NOT TESTED"
    $httpCode = ""
    $ipAddress = ""
    $failureReason = ""
    $overallStatus = "FAIL"

    # DNS resolution
    try {
        $dns = @(Resolve-DnsName -Name $endpoint.HostName -Type A -ErrorAction Stop |
            Where-Object { $_.IPAddress })
        if ($dns.Count -eq 0) { throw "No IPv4 address found" }
        $ipAddress = $dns[0].IPAddress
        $dnsStatus = "PASS"
    }
    catch {
        $failureReason = "DNS resolution failed: $($_.Exception.Message)"
    }

    # TCP connectivity
    if ($dnsStatus -eq "PASS") {
        try {
            $tcp = Test-NetConnection -ComputerName $ipAddress -Port ([int]$endpoint.Port) `
                -InformationLevel Quiet -WarningAction SilentlyContinue
            if ($tcp) {
                $tcpStatus = "PASS"
            }
            else {
                $tcpStatus = "FAIL"
                $failureReason = "TCP connection failed"
            }
        }
        catch {
            $tcpStatus = "FAIL"
            $failureReason = "TCP test error: $($_.Exception.Message)"
        }
    }

    # HTTP / HTTPS endpoint testing
    if ($tcpStatus -eq "PASS") {
        try {
            $response = Invoke-WebRequest -Uri $endpoint.Url -UseBasicParsing `
                -TimeoutSec 15 -ErrorAction Stop
            $httpCode = [int]$response.StatusCode
            if ($httpCode -ge 200 -and $httpCode -lt 300) {
                $apiStatus = "PASS"
                $overallStatus = "PASS"
            }
            else {
                $apiStatus = "FAIL"
                $failureReason = "Unexpected HTTP status: $httpCode"
            }
        }
        catch {
            $apiStatus = "FAIL"
            $failureReason = $_.Exception.Message
            if ($_.Exception.Response) {
                $httpCode = [int]$_.Exception.Response.StatusCode
            }
        }
    }

    # Generate structured result
    [PSCustomObject]@{
        DeviceName    = $endpoint.DeviceName
        HostName      = $endpoint.HostName
        IPAddress     = $ipAddress
        Port          = $endpoint.Port
        DNSStatus     = $dnsStatus
        TCPStatus     = $tcpStatus
        APIStatus     = $apiStatus
        HTTPCode      = $httpCode
        OverallStatus = $overallStatus
        FailureReason = $failureReason
        SourceMachine = $env:COMPUTERNAME
        Timestamp     = [DateTime]::UtcNow.ToString("o")
    }
})

# Display results
$results | Format-Table DeviceName, DNSStatus, TCPStatus, APIStatus, HTTPCode, OverallStatus -AutoSize

# Generate complete report
$results | Export-Csv "$PSScriptRoot\connectivity-report.csv" -NoTypeInformation

# Filter failed endpoints
$failed = @($results | Where-Object { $_.OverallStatus -eq "FAIL" })
if ($failed.Count -gt 0) {
    $failed | Export-Csv "$PSScriptRoot\failed-endpoints.csv" -NoTypeInformation
}
else {
    # Clear previous failure results, leaving only the header
    $header = @($results | ConvertTo-Csv -NoTypeInformation | Select-Object -First 1)
    $header | Set-Content "$PSScriptRoot\failed-endpoints.csv"
}

# Display summary
Write-Host "===== CONNECTIVITY SUMMARY ====="
Write-Host "Total Endpoints: $($results.Count)"
Write-Host "Passed: $($results.Count - $failed.Count)"
Write-Host "Failed: $($failed.Count)"
Write-Host "Reports generated successfully."
