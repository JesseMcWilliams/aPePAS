#Requires -Version 5.1
<#
.SYNOPSIS
    Pester unit tests for APIModules\Custom\Invoke-CustomTestApi.ps1.

.NOTES
    Test API is interactive only: the method comes from Read-Host, the path, query and body
    from Show-FieldPrompt, and the next step from Read-MenuChoice. Those driver functions, and
    Invoke-TokenInvalidate / Invoke-TokenRefresh / Invoke-FileWriteWithRetry, are defined
    here as global stubs and mocked per test. Read-MenuChoice answers come from a queue
    ($script:MenuAnswers) so one test can run several requests. Invoke-WebRequest is mocked,
    so no request leaves the machine.
#>

BeforeAll {
    $script:LoggingPath = Join-Path $PSScriptRoot '..\..\Modules\CyberArkLogging.psm1'
    $script:CommsPath   = Join-Path $PSScriptRoot '..\..\Modules\CyberArkComms.psm1'
    $script:ModulePath  = Join-Path $PSScriptRoot '..\..\APIModules\Custom\Invoke-CustomTestApi.ps1'

    Import-Module $script:LoggingPath -Force -ErrorAction Stop
    Import-Module $script:CommsPath   -Force -ErrorAction Stop

    # Driver functions the module calls (defined in Driver\*.ps1 in a real run).
    function global:Show-FieldPrompt         { param($Label, $Description, [switch]$Required) return '' }
    function global:Read-MenuChoice          { param($Prompt) return 'B' }
    function global:Invoke-TokenInvalidate   { }
    function global:Invoke-TokenRefresh      { return $false }
    function global:Invoke-FileWriteWithRetry { param($Path, [scriptblock]$Action) & $Action; return $true }

    . $script:ModulePath

    Initialize-CyberArkLog -Destination 'Console' -ProfileName 'CustomTestApiTests' -MinLevel 'ERROR'

    function script:New-TestToken {
        param([string]$Bearer = 'mock-token')
        [PSCustomObject]@{
            Token      = $Bearer
            Headers    = @{ Authorization = "Bearer $Bearer"; 'Content-Type' = 'application/json' }
            Expiry     = (Get-Date).AddHours(1).ToUniversalTime()
            SystemType = 'SelfHosted'
            AuthMethod = 'CyberArk'
            BaseURL    = 'https://pvwa.company.com/PasswordVault/'
        }
    }

    function script:New-WebResponse {
        param([int]$StatusCode = 200, [string]$Content = '{"value":[]}')
        [PSCustomObject]@{ StatusCode = $StatusCode; Content = $Content; Headers = @{ 'X-Test' = @('a', 'b') } }
    }

    # Answers the module's prompts. Field values are keyed by Show-FieldPrompt -Label.
    function script:Set-Prompts {
        param([string]$Method = '1', [hashtable]$Fields = @{}, [string[]]$Menu = @('B'))
        $script:MethodAnswer = $Method
        $script:FieldAnswers = $Fields
        $script:MenuAnswers  = [System.Collections.Generic.Queue[string]]::new()
        foreach ($m in $Menu) { $script:MenuAnswers.Enqueue($m) }
        Mock Read-Host        { $script:MethodAnswer }
        Mock Show-FieldPrompt { if ($script:FieldAnswers.ContainsKey($Label)) { $script:FieldAnswers[$Label] } else { '' } }
        Mock Read-MenuChoice  { if ($script:MenuAnswers.Count -gt 0) { $script:MenuAnswers.Dequeue() } else { 'B' } }
    }
}

AfterAll {
    Close-CyberArkLog -ErrorAction SilentlyContinue
    foreach ($fn in 'Show-FieldPrompt', 'Read-MenuChoice', 'Invoke-TokenInvalidate', 'Invoke-TokenRefresh', 'Invoke-FileWriteWithRetry') {
        Remove-Item "Function:\global:$fn" -ErrorAction SilentlyContinue
    }
}

Describe 'ModuleMeta' {
    It 'TA01 - identity, systems and the interactive-only flags' {
        $ModuleMeta.Name               | Should -Be 'Test API'
        $ModuleMeta.Category           | Should -Be 'Custom'
        $ModuleMeta.Action             | Should -Be 'TestApi'
        $ModuleMeta.SupportedSystems   | Should -Contain 'SelfHosted'
        $ModuleMeta.SupportedSystems   | Should -Contain 'ISPSS'
        $ModuleMeta.SupportsAutomation | Should -BeFalse
        $ModuleMeta.AcceptsInputFile   | Should -BeFalse
    }
}

Describe 'Invoke-CustomTestApi' {
    BeforeEach {
        $script:ActiveProfile = [PSCustomObject]@{ ProfileName = 'TestApiProfile'; IgnoreSSL = $false; OutputFolder = '' }
        $script:SessionToken  = New-TestToken
        Mock Write-Host { }
        Mock Add-CyberArkLogSummaryEntry { }
        Mock Disable-SSLValidation { }
        Mock Invoke-WebRequest { New-WebResponse }
    }

    It 'TA02 - a GET drops /PasswordVault from the base URL and appends the query string' {
        Set-Prompts -Method '1' -Fields @{ 'API Path' = 'API/Safes'; 'Query Params' = 'limit=5' }
        $null = Invoke-CustomTestApi -Token $script:SessionToken
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Uri -eq 'https://pvwa.company.com/API/Safes?limit=5' -and $Method -eq 'GET' -and -not $Body
        }
    }

    It 'TA03 - a last path segment with a period gets a trailing slash' {
        Set-Prompts -Fields @{ 'API Path' = '/API/Users/first.last' }
        $null = Invoke-CustomTestApi -Token $script:SessionToken
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://pvwa.company.com/API/Users/first.last/' }
    }

    It 'TA04 - a POST sends valid JSON compressed, with a JSON content type, and never asks for query params' {
        Set-Prompts -Method '2' -Fields @{ 'API Path' = '/API/Safes'; 'Body (JSON)' = '{ "SafeName" : "S1" }'; 'Query Params' = 'should=not' }
        $null = Invoke-CustomTestApi -Token $script:SessionToken
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'POST' -and $Body -eq '{"SafeName":"S1"}' -and $ContentType -eq 'application/json' -and $Uri -eq 'https://pvwa.company.com/API/Safes'
        }
        Should -Invoke Show-FieldPrompt -Times 0 -ParameterFilter { $Label -eq 'Query Params' }
    }

    It 'TA05 - a body that is not valid JSON is sent as typed' {
        Set-Prompts -Method 'put' -Fields @{ 'API Path' = '/API/Safes/S1'; 'Body (JSON)' = ' not-json ' }
        $null = Invoke-CustomTestApi -Token $script:SessionToken
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Method -eq 'PUT' -and $Body -eq 'not-json' }
    }

    It 'TA06 - a DELETE sends no body and no body prompt' {
        Set-Prompts -Method '5' -Fields @{ 'API Path' = '/API/Safes/S1'; 'Body (JSON)' = '{"x":1}' }
        $null = Invoke-CustomTestApi -Token $script:SessionToken
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Method -eq 'DELETE' -and -not $Body }
        Should -Invoke Show-FieldPrompt -Times 0 -ParameterFilter { $Label -eq 'Body (JSON)' }
    }

    It 'TA07 - a success fills the result row and adds one summary entry' {
        Set-Prompts -Fields @{ 'API Path' = '/API/Safes' }
        $result = Invoke-CustomTestApi -Token $script:SessionToken
        $result.ItemsProcessed       | Should -Be 1
        $result.Successes            | Should -Be 1
        $result.Failures             | Should -Be 0
        $result.IsFatal              | Should -BeFalse
        $result.Results.Count        | Should -Be 1
        $result.Results[0].StatusCode | Should -Be 200
        $result.Results[0].Path      | Should -Be '/API/Safes'
        Should -Invoke Add-CyberArkLogSummaryEntry -Times 1 -Exactly -ParameterFilter { $ModuleName -eq 'Test API' -and $Successes -eq 1 }
    }

    It 'TA08 - an HTTP error is recorded as a failure with its message' {
        Set-Prompts -Fields @{ 'API Path' = '/API/Nope' }
        Mock Invoke-WebRequest { throw 'simulated 404' }
        Mock Get-CyberArkHttpErrorResponse { [PSCustomObject]@{ StatusCode = 404; Body = '{"ErrorCode":"X"}'; Headers = @{}; Message = 'Not Found' } }
        $result = Invoke-CustomTestApi -Token $script:SessionToken
        $result.Failures                | Should -Be 1
        $result.Successes               | Should -Be 0
        $result.Errors[0].ErrorMessage  | Should -Be 'Not Found'
        $result.Results[0].StatusCode   | Should -Be 404
        $result.Results[0].Success      | Should -BeFalse
    }

    It 'TA09 - a 401 invalidates and refreshes the token, then retries with the new token' {
        Set-Prompts -Fields @{ 'API Path' = '/API/Safes' }
        $script:IwrCalls = 0
        Mock Invoke-WebRequest {
            $script:IwrCalls++
            if ($script:IwrCalls -eq 1) { throw 'simulated 401' }
            New-WebResponse
        }
        Mock Get-CyberArkHttpErrorResponse { [PSCustomObject]@{ StatusCode = 401; Body = ''; Headers = @{}; Message = 'Unauthorized' } }
        Mock Invoke-TokenInvalidate { }
        Mock Invoke-TokenRefresh { $script:SessionToken = New-TestToken -Bearer 'fresh-token'; $true }

        $result = Invoke-CustomTestApi -Token $script:SessionToken

        Should -Invoke Invoke-TokenInvalidate -Times 1 -Exactly
        Should -Invoke Invoke-WebRequest -Times 2 -Exactly
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Headers['Authorization'] -eq 'Bearer fresh-token' }
        $result.Successes | Should -Be 1
        $result.IsFatal   | Should -BeFalse
    }

    It 'TA10 - a 401 whose refresh fails is fatal and stops without the next-step menu' {
        Set-Prompts -Fields @{ 'API Path' = '/API/Safes' }
        Mock Invoke-WebRequest { throw 'simulated 401' }
        Mock Get-CyberArkHttpErrorResponse { [PSCustomObject]@{ StatusCode = 401; Body = ''; Headers = @{}; Message = 'Unauthorized' } }
        Mock Invoke-TokenRefresh { $false }

        $result = Invoke-CustomTestApi -Token $script:SessionToken

        $result.IsFatal | Should -BeTrue
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly
        Should -Invoke Read-MenuChoice -Times 0
    }

    It 'TA11 - [A] runs another request and [R] repeats the last one without asking for the path again' {
        Set-Prompts -Fields @{ 'API Path' = '/API/Safes' } -Menu @('A', 'R', 'B')
        $result = Invoke-CustomTestApi -Token $script:SessionToken
        $result.ItemsProcessed | Should -Be 3
        Should -Invoke Invoke-WebRequest -Times 3 -Exactly
        Should -Invoke Show-FieldPrompt -Times 2 -Exactly -ParameterFilter { $Label -eq 'API Path' }
    }

    It 'TA12 - [S] saves the run history as JSON with secret headers masked' {
        $folder = Join-Path $TestDrive 'ta12'
        $script:ActiveProfile.OutputFolder = $folder
        Set-Prompts -Fields @{ 'API Path' = '/API/Safes' } -Menu @('S', 'B')

        $null = Invoke-CustomTestApi -Token $script:SessionToken

        $files = @(Get-ChildItem -LiteralPath $folder -Filter 'TestAPI_*.json')
        $files.Count | Should -Be 1
        $raw = Get-Content -LiteralPath $files[0].FullName -Raw
        $raw | Should -Not -Match 'mock-token'
        $saved = $raw | ConvertFrom-Json
        $saved.RequestHeaders.Authorization  | Should -Be '***'
        $saved.RequestHeaders.'Content-Type' | Should -Be 'application/json'
        $saved.Uri                           | Should -Be 'https://pvwa.company.com/API/Safes'
        $saved.ResponseHeaders.'X-Test'      | Should -Be 'a, b'
    }

    It 'TA13 - IgnoreSSL in the profile turns off certificate validation through the Comms helper' {
        $script:ActiveProfile.IgnoreSSL = $true
        Set-Prompts -Fields @{ 'API Path' = '/API/Safes' }
        $null = Invoke-CustomTestApi -Token $script:SessionToken
        Should -Invoke Disable-SSLValidation -Times 1 -Exactly
    }

    It 'TA14 - a blank API path asks again instead of sending a request' {
        $script:PathAnswers = [System.Collections.Generic.Queue[string]]::new()
        $script:PathAnswers.Enqueue('')
        $script:PathAnswers.Enqueue('/API/Safes')
        Set-Prompts
        Mock Show-FieldPrompt { $script:PathAnswers.Dequeue() } -ParameterFilter { $Label -eq 'API Path' }
        $result = Invoke-CustomTestApi -Token $script:SessionToken
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://pvwa.company.com/API/Safes' }
        $result.ItemsProcessed | Should -Be 1
    }
}
