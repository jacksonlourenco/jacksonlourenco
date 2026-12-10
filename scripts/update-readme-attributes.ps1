Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$readmePath = Join-Path (Split-Path -Parent $PSScriptRoot) "README.md"
$readme = [System.IO.File]::ReadAllText($readmePath)
$originalReadme = $readme

# ---- Config fixa ----
$birthDate = Get-Date "2001-05-19"
$otherCompanyMonths = 13
$currentCompanyStart = Get-Date "2025-10-01"
# ---------------------

# Edite este mapa para alterar cargo/data/empresa de cada boss.
$bossMap = @(
    @{ Number = 1; Role = "Entrar no mercado de trabalho"; DateCompany = "06/2022 - DiamondBigger"; Monster = "Kyodaija"; Slug = "kyodaija" }
    @{ Number = 2; Role = "Estágio"; DateCompany = "06/2022 - DiamondBigger"; Monster = "Kyodaigumo"; Slug = "kyodaigumo" }
    @{ Number = 3; Role = "Assistente"; DateCompany = "10/2025 - Capgemini"; Monster = "Manda"; Slug = "manda" }
    @{ Number = 4; Role = "Desenvolvedor Júnior"; DateCompany = "06/2026 - PremierSoft"; Monster = "Shukaku"; Slug = "shukaku" }
    @{ Number = 5; Role = "Desenvolvedor Pleno"; DateCompany = "MM/AAAA - Empresa"; Monster = "Gyūki"; Slug = "gyuki" }
    @{ Number = 6; Role = "Desenvolvedor Sênior"; DateCompany = "MM/AAAA - Empresa"; Monster = "Kurama"; Slug = "kurama" }
    @{ Number = 7; Role = "Tech Lead / Engenheiro"; DateCompany = "MM/AAAA - Empresa"; Monster = "Jūbi"; Slug = "jubi" }
)

function Get-CompletedMonths([datetime]$start, [datetime]$end) {
    if ($end -lt $start) { return 0 }
    $months = (($end.Year - $start.Year) * 12) + ($end.Month - $start.Month)
    if ($end.Day -lt $start.Day) { $months -= 1 }
    return [Math]::Max(0, $months)
}

function Get-Age([datetime]$birth, [datetime]$today) {
    $age = $today.Year - $birth.Year
    if (($today.Month -lt $birth.Month) -or (($today.Month -eq $birth.Month) -and ($today.Day -lt $birth.Day))) { $age -= 1 }
    return [Math]::Max(0, $age)
}

function Clamp100([int]$value) { return [Math]::Min(100, [Math]::Max(0, $value)) }

function MakeBar([int]$value) {
    $filled = [Math]::Floor($value / 10)
    $empty = 10 - $filled
    return ("█" * $filled) + ("░" * $empty)
}

function HudLine([string]$label, [string]$value) {
    $text = "║ $label$value"
    return $text.PadRight(21) + "║"
}

function UrlEncode([string]$value) {
    return [uri]::EscapeDataString($value) -replace "\+", "%20"
}

# Leitura do estado atual do checklist (aceita [x]/[X])
$checkedByBoss = @{}
foreach ($boss in $bossMap) {
    $pattern = "(?im)^-\s*\[([x ])\]\s*Boss\s+$($boss.Number):"
    $m = [regex]::Match($readme, $pattern)
    if ($m.Success -and $m.Groups[1].Value.ToLower() -eq "x") {
        $checkedByBoss[$boss.Number] = $true
    } else {
        $checkedByBoss[$boss.Number] = $false
    }
}

# Only consecutive victories unlock the next form.
$promotionsCompleted = 0
foreach ($boss in $bossMap) {
    if (!$checkedByBoss[$boss.Number]) { break }
    $promotionsCompleted++
}
$characterLevel = [Math]::Min($bossMap.Count, 1 + $promotionsCompleted)

if ($promotionsCompleted -eq 0) {
    $currentRole = "Aprendiz"
} else {
    $currentRole = ($bossMap[$promotionsCompleted - 1]).Role
}

$rankOrder = @("E", "D", "C", "B", "A", "S", "SS")
$rankIndex = [Math]::Min($promotionsCompleted, ($rankOrder.Count - 1))
$rank = $rankOrder[$rankIndex]

$today = [TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTimeOffset]::UtcNow, 'America/Sao_Paulo').Date
$age = Get-Age -birth $birthDate -today $today
$lastBirthday = $birthDate.Date.AddYears($age)
$nextBirthday = $birthDate.Date.AddYears($age + 1)
$cycleProgress = ($today - $lastBirthday).Days / ($nextBirthday - $lastBirthday).Days
$xp = [int][Math]::Floor(10000 * (0.6 * $cycleProgress + 0.4 * $cycleProgress * $cycleProgress))
$xpText = $xp.ToString('N0', [cultureinfo]'pt-BR')
$xpLine = 'Nível **{0}** · `{1}` · {2} / 10.000 XP' -f $age, (MakeBar ([Math]::Floor($xp / 100))), $xpText
$statusPanel = @"
<!-- PLAYER_STATUS:START -->
**Jackson André Lourenço**<br />
Rank **$rank** · $currentRole<br />
$xpLine
<!-- PLAYER_STATUS:END -->
"@
$readme = [regex]::Replace($readme, '(?s)<!-- PLAYER_STATUS:START -->.*?<!-- PLAYER_STATUS:END -->', $statusPanel)

$nextBoss = if ($promotionsCompleted -lt $bossMap.Count) {
    $bossMap[$promotionsCompleted]
}
$encounter = if ($null -eq $nextBoss) {
    '**Raid completa.** [Consultar o bestiário](docs/bestiario.md).'
} else {
    $bestiaryPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'docs/bestiario.md'
    $bestiary = [IO.File]::ReadAllText($bestiaryPath)
    $descriptionPattern = '(?s)<a name="' + [regex]::Escape($nextBoss.Slug) + '"></a>.*?\*\*Marco de carreira\*\*[^\r\n]*\r?\n\r?\n([^\r\n]+)'
    $description = [regex]::Match($bestiary, $descriptionPattern).Groups[1].Value
    @"
<p align="center">
  <a href="docs/bestiario.md#$($nextBoss.Slug)"><img src="assets/images/bestiario/$($nextBoss.Number)-$($nextBoss.Slug).png" width="420" alt="$($nextBoss.Monster) em pixel art" /></a>
</p>

**[$($nextBoss.Monster)](docs/bestiario.md#$($nextBoss.Slug))**<br />
**Marco de carreira** · $($nextBoss.Role)<br />
$description
"@
}
$nextBossBlock = @"
<!-- NEXT_BOSS:START -->
$encounter
<!-- NEXT_BOSS:END -->
"@
$readme = [regex]::Replace($readme, '(?s)<!-- NEXT_BOSS:START -->.*?<!-- NEXT_BOSS:END -->', $nextBossBlock)
$vida = Clamp100 ($age * 2)
$currentCompanyMonths = Get-CompletedMonths -start $currentCompanyStart -end $today
$agilidade = Clamp100 ($otherCompanyMonths + $currentCompanyMonths)
$ataque = Clamp100 (10 + ($characterLevel * 12))
$defesa = Clamp100 (8 + ($characterLevel * 12))

$attributesBlock = [string]::Join("`n", @(
    '```text'
    "ATAQUE    [$(MakeBar $ataque)] $ataque"
    "DEFESA    [$(MakeBar $defesa)] $defesa"
    "VIDA      [$(MakeBar $vida)] $vida"
    "AGILIDADE [$(MakeBar $agilidade)] $agilidade"
    '```'
))
$readme = [regex]::Replace($readme, '(?s)```text\s*ATAQUE.*?```', $attributesBlock, 1)

$readme = [regex]::Replace($readme, '║ Rank:.*?║', (HudLine "Rank: " $rank), 1)
$roleLine = HudLine "Cargo: " $currentRole
if ($readme -match '║ Cargo:.*?║') {
    $readme = [regex]::Replace($readme, '║ Cargo:.*?║', $roleLine, 1)
} else {
    $readme = $readme -replace '(?m)(║ Rank:.*?║\r?\n)', ('$1' + $roleLine + "`n")
}

$forms = @(
    @{ Slug = 'genin'; Name = 'Genin' }
    @{ Slug = 'marca-maldicao'; Name = 'Marca da Maldição' }
    @{ Slug = 'hebi'; Name = 'Hebi' }
    @{ Slug = 'akatsuki'; Name = 'Akatsuki' }
    @{ Slug = 'susanoo'; Name = 'Susanoo' }
    @{ Slug = 'rinnesharingan'; Name = 'Rinnesharingan' }
    @{ Slug = 'shadow-hokage'; Name = 'Shadow Hokage' }
)
$form = $forms[$characterLevel - 1]
$avatar = @"
<!-- PLAYER_AVATAR:START -->
<p align="center">
  <a href="docs/evolucao-avatar.md"><img src="assets/images/evolucao/$characterLevel-$($form.Slug)-referencia.png" width="360" alt="Jackson em pixel art: $($form.Name)" /></a>
</p>

**Forma $characterLevel de $($forms.Count)** · $($form.Name)
<!-- PLAYER_AVATAR:END -->
"@
$readme = [regex]::Replace($readme, '(?s)<!-- PLAYER_AVATAR:START -->.*?<!-- PLAYER_AVATAR:END -->', $avatar)

# Regenera bloco de bosses com data/empresa
$bossLines = foreach ($boss in $bossMap) {
    $checked = if ($checkedByBoss[$boss.Number]) { "x" } else { " " }
    "- [$checked] Boss $($boss.Number): **$($boss.Monster)** / $($boss.Role) - $($boss.DateCompany)"
}
$bossBlock = [string]::Join("`n", @("<!-- BOSSES:START -->") + $bossLines + @("<!-- BOSSES:END -->"))
$readme = [regex]::Replace($readme, '(?s)<!-- BOSSES:START -->.*?<!-- BOSSES:END -->', $bossBlock, 1)


if ($readme -cne $originalReadme) {
    [System.IO.File]::WriteAllText($readmePath, $readme)
}
Write-Host "README atualizado: level=$characterLevel, rank=$rank, cargo=$currentRole, bosses=$promotionsCompleted"
