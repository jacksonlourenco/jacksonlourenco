Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Gera o card "Shinobi Status" (SVG) e os blocos dinâmicos do README.
# Fonte de dados: data/profile.json (edite lá nome, área, bosses derrotados etc.).

$root = Split-Path -Parent $PSScriptRoot
$utf8 = New-Object System.Text.UTF8Encoding($false)
$readmePath = Join-Path $root "README.md"
$profilePath = Join-Path $root "data/profile.json"
$statsCachePath = Join-Path $root "data/stats-cache.json"
$svgPath = Join-Path $root "assets/status/shinobi-status.svg"

$profile = [IO.File]::ReadAllText($profilePath, $utf8) | ConvertFrom-Json
$readme = [IO.File]::ReadAllText($readmePath, $utf8)
$originalReadme = $readme
$ptBR = [cultureinfo]'pt-BR'

function Get-Age([datetime]$birth, [datetime]$today) {
    $age = $today.Year - $birth.Year
    if (($today.Month -lt $birth.Month) -or (($today.Month -eq $birth.Month) -and ($today.Day -lt $birth.Day))) { $age -= 1 }
    return [Math]::Max(0, $age)
}
function Clamp100([int]$value) { return [Math]::Min(100, [Math]::Max(0, $value)) }
function MakeBar([int]$value) {
    $filled = [Math]::Floor($value / 10)
    return ("█" * $filled) + ("░" * (10 - $filled))
}
function Esc([string]$text) { return [System.Security.SecurityElement]::Escape($text) }
function Fmt([int]$n) { return $n.ToString('N0', $ptBR) }
function DataUri([string]$relative) {
    $bytes = [IO.File]::ReadAllBytes((Join-Path $root $relative))
    return "data:image/png;base64," + [Convert]::ToBase64String($bytes)
}

# ---- Datas ----
try { $tz = [TimeZoneInfo]::FindSystemTimeZoneById($profile.timeZone) }
catch { $tz = [TimeZoneInfo]::FindSystemTimeZoneById("E. South America Standard Time") } # Windows
$today = [TimeZoneInfo]::ConvertTime([DateTimeOffset]::UtcNow, $tz).Date
$birthDate = [datetime]::ParseExact($profile.birthDate, 'yyyy-MM-dd', $null)

# ---- Progressão: só vitórias consecutivas contam ----
$bosses = @($profile.bosses)
$forms = @($profile.forms)
$slain = 0
foreach ($b in $bosses) { if (!$b.defeated) { break }; $slain++ }
$formIndex = [Math]::Min($forms.Count - 1, $slain)
$form = $forms[$formIndex]
$ranks = @("E", "D", "C", "B", "A", "S", "SS")
$rankIndex = [Math]::Min($slain, $ranks.Count - 1)
$rank = $ranks[$rankIndex]
$currentRole = if ($slain -eq 0) { "Aprendiz" } else { $bosses[$slain - 1].role }
$nextBoss = if ($slain -lt $bosses.Count) { $bosses[$slain] } else { $null }

# ---- Level = idade; XP = fração do ano desde o último aniversário (curva exponencial) ----
$age = Get-Age $birthDate $today
$lastBirthday = $birthDate.AddYears($age)
$nextBirthday = $birthDate.AddYears($age + 1)
$cycle = ($today - $lastBirthday).Days / ($nextBirthday - $lastBirthday).Days
$xp = [int][Math]::Floor(10000 * (0.6 * $cycle + 0.4 * $cycle * $cycle))
$xpRatio = $xp / 10000

# ---- HP do boss = tempo restante até a próxima promoção ----
$roleStart = [datetime]::ParseExact($profile.currentRoleStart, 'yyyy-MM-dd', $null)
$targetDays = ($roleStart.AddMonths([int]$profile.monthsToNextPromotion) - $roleStart).Days
$daysInRole = [Math]::Max(0, ($today - $roleStart).Days)
$bossMaxHp = 10000
$damage = [int][Math]::Min($bossMaxHp - 1, [Math]::Floor($bossMaxHp * $daysInRole / $targetDays))
$hpRatio = ($bossMaxHp - $damage) / $bossMaxHp

# ---- Estatísticas do GitHub (com cache se a API falhar) ----
$stats = @{ commits = 0; quests = 0 }
if (Test-Path $statsCachePath) {
    $cached = [IO.File]::ReadAllText($statsCachePath, $utf8) | ConvertFrom-Json
    $stats.commits = [int]$cached.commits; $stats.quests = [int]$cached.quests
}
$headers = @{ "User-Agent" = "profile-readme-updater"; "Accept" = "application/vnd.github+json" }
if ($env:GITHUB_TOKEN) { $headers["Authorization"] = "Bearer $($env:GITHUB_TOKEN)" }
try {
    $user = Invoke-RestMethod -Uri "https://api.github.com/users/$($profile.githubUser)" -Headers $headers
    $stats.quests = [int]$user.public_repos
    $search = Invoke-RestMethod -Uri "https://api.github.com/search/commits?q=author:$($profile.githubUser)&per_page=1" -Headers $headers
    $stats.commits = [int]$search.total_count
    [IO.File]::WriteAllText($statsCachePath, (($stats | ConvertTo-Json) + "`n"), $utf8)
} catch {
    Write-Warning "GitHub API indisponível, usando cache: $($_.Exception.Message)"
}

# ---- SVG ----
$W = 860; $H = 640
$c = @{
    bg = "#11121a"; panel = "#1a1b27"; stroke = "#2a2c3d"; text = "#d6d8e3"; muted = "#8a8da3"
    name = "#b794f6"; rank = "#7f9cff"; xp = "#8b5cf6"; track = "#2a2b3c"; hp = "#c2414b"; hpTrack = "#3a232a"
}
$sb = New-Object System.Text.StringBuilder
function Add([string]$s) { [void]$sb.AppendLine($s) }

$avatarUri = DataUri $form.image
$petUri = DataUri $profile.companion.image

Add "<svg xmlns=`"http://www.w3.org/2000/svg`" width=`"$W`" height=`"$H`" viewBox=`"0 0 $W $H`" role=`"img`" aria-label=`"Shinobi Status de $(Esc $profile.name)`">"
Add "<defs>"
Add "  <clipPath id=`"av`"><rect x=`"24`" y=`"24`" width=`"168`" height=`"168`" rx=`"12`"/></clipPath>"
Add "  <clipPath id=`"bs`"><rect x=`"24`" y=`"250`" width=`"168`" height=`"168`" rx=`"12`"/></clipPath>"
Add "  <linearGradient id=`"avbg`" x1=`"0`" y1=`"0`" x2=`"0`" y2=`"1`"><stop offset=`"0`" stop-color=`"#2b2045`"/><stop offset=`"1`" stop-color=`"#16151f`"/></linearGradient>"
Add "  <linearGradient id=`"xpg`" x1=`"0`" y1=`"0`" x2=`"1`" y2=`"0`"><stop offset=`"0`" stop-color=`"#7c4ddb`"/><stop offset=`"1`" stop-color=`"#a78bfa`"/></linearGradient>"
Add "</defs>"
Add "<style>text{font-family:'Segoe UI',Ubuntu,'Helvetica Neue',Arial,sans-serif} .l{font-size:12px;fill:$($c.muted);letter-spacing:1px} .t{fill:$($c.text)}</style>"
Add "<rect x=`"0.5`" y=`"0.5`" width=`"$($W-1)`" height=`"$($H-1)`" rx=`"14`" fill=`"$($c.bg)`" stroke=`"$($c.stroke)`"/>"

# Bloco 1 — jogador
$sx = 212; $petX = 700; $barEnd = $petX - 24; $barW = $barEnd - $sx
Add "<rect x=`"24`" y=`"24`" width=`"168`" height=`"168`" rx=`"12`" fill=`"url(#avbg)`"/>"
Add "<image href=`"$avatarUri`" x=`"13`" y=`"26`" width=`"190`" height=`"190`" clip-path=`"url(#av)`" preserveAspectRatio=`"xMidYMid meet`"/>"
Add "<rect x=`"24`" y=`"24`" width=`"168`" height=`"168`" rx=`"12`" fill=`"none`" stroke=`"#3b2f5c`"/>"
Add "<text x=`"$sx`" y=`"44`" class=`"l`">SHINOBI STATUS</text>"
Add "<text x=`"$sx`" y=`"80`" font-size=`"26`" font-weight=`"700`" fill=`"$($c.name)`">$(Esc $profile.name.ToUpper())</text>"
Add "<text x=`"$sx`" y=`"110`" font-size=`"15`" font-weight=`"700`" fill=`"$($c.rank)`" letter-spacing=`"0.5`">RANK $rank — $(Esc $form.name.ToUpper())</text>"
Add "<text x=`"$sx`" y=`"136`" font-size=`"14`" class=`"t`">$(Esc $profile.area)</text>"
Add "<text x=`"$sx`" y=`"166`" font-size=`"13`" class=`"t`" font-weight=`"600`">LEVEL $age</text>"
Add "<text x=`"$barEnd`" y=`"166`" font-size=`"13`" class=`"t`" text-anchor=`"end`">$(Fmt $xp) / 10.000 XP</text>"
Add "<rect x=`"$sx`" y=`"176`" width=`"$barW`" height=`"9`" rx=`"4.5`" fill=`"$($c.track)`"/>"
Add "<rect x=`"$sx`" y=`"176`" width=`"$([Math]::Max(9, [Math]::Round($barW * $xpRatio)))`" height=`"9`" rx=`"4.5`" fill=`"url(#xpg)`"/>"

# Summon
Add "<rect x=`"$petX`" y=`"24`" width=`"136`" height=`"168`" rx=`"12`" fill=`"$($c.panel)`" stroke=`"$($c.stroke)`"/>"
Add "<text x=`"$($petX+68)`" y=`"44`" class=`"l`" text-anchor=`"middle`">$(Esc $profile.companion.title.ToUpper())</text>"
Add "<image href=`"$petUri`" x=`"$($petX+14)`" y=`"50`" width=`"108`" height=`"108`"/>"
Add "<text x=`"$($petX+68)`" y=`"178`" font-size=`"14`" font-weight=`"700`" fill=`"$($c.name)`" text-anchor=`"middle`">$(Esc $profile.companion.name)</text>"

Add "<line x1=`"24`" y1=`"214`" x2=`"$($W-24)`" y2=`"214`" stroke=`"$($c.stroke)`"/>"

# Bloco 2 — boss atual
if ($null -ne $nextBoss) {
    $bossUri = DataUri ("assets/images/bestiario/{0}-{1}.png" -f $nextBoss.number, $nextBoss.slug)
    $bx = 212; $bEnd = $W - 24; $bW = $bEnd - $bx
    Add "<text x=`"24`" y=`"238`" class=`"l`">CURRENT BOSS — $(Esc $nextBoss.epithet.ToUpper())</text>"
    Add "<rect x=`"24`" y=`"250`" width=`"168`" height=`"168`" rx=`"12`" fill=`"#1d1a22`"/>"
    Add "<image href=`"$bossUri`" x=`"24`" y=`"250`" width=`"168`" height=`"168`" clip-path=`"url(#bs)`"/>"
    Add "<rect x=`"24`" y=`"250`" width=`"168`" height=`"168`" rx=`"12`" fill=`"none`" stroke=`"#4a2a33`"/>"
    Add "<text x=`"$bx`" y=`"284`" font-size=`"26`" font-weight=`"700`" fill=`"$($c.name)`">$(Esc $nextBoss.monster.ToUpper())</text>"
    Add "<text x=`"$bx`" y=`"312`" font-size=`"14`" class=`"t`">Objetivo: <tspan font-weight=`"700`" fill=`"#ffffff`">$(Esc $nextBoss.role)</tspan></text>"
    Add "<text x=`"$bx`" y=`"348`" class=`"l`">HP REMAINING</text>"
    Add "<text x=`"$bEnd`" y=`"348`" font-size=`"13`" fill=`"#e06470`" text-anchor=`"end`" font-weight=`"600`">$([Math]::Round($hpRatio * 100))%</text>"
    Add "<rect x=`"$bx`" y=`"358`" width=`"$bW`" height=`"12`" rx=`"6`" fill=`"$($c.hpTrack)`"/>"
    Add "<rect x=`"$bx`" y=`"358`" width=`"$([Math]::Max(12, [Math]::Round($bW * $hpRatio)))`" height=`"12`" rx=`"6`" fill=`"$($c.hp)`"/>"
    Add "<text x=`"$bx`" y=`"396`" font-size=`"13`" class=`"t`">$(Fmt $damage) de dano causado · $daysInRole dias como $(Esc $currentRole)</text>"
} else {
    Add "<text x=`"24`" y=`"238`" class=`"l`">RAID COMPLETA</text>"
    Add "<text x=`"212`" y=`"330`" font-size=`"26`" font-weight=`"700`" fill=`"$($c.name)`">Todos os bosses derrotados</text>"
}

# Bloco 3 — grid de estatísticas
$gy = 438; $gap = 12; $gw = ($W - 48 - 2 * $gap) / 3
$cells = @(
    @{ v = (Fmt $stats.commits); l = "COMMITS" }
    @{ v = ("{0:00} / {1:00}" -f $slain, $bosses.Count); l = "BOSSES SLAIN" }
    @{ v = (Fmt $stats.quests); l = "QUESTS" }
)
for ($i = 0; $i -lt 3; $i++) {
    $x = 24 + $i * ($gw + $gap); $cx = $x + $gw / 2
    Add "<rect x=`"$x`" y=`"$gy`" width=`"$gw`" height=`"76`" rx=`"10`" fill=`"$($c.panel)`" stroke=`"$($c.stroke)`"/>"
    Add "<text x=`"$cx`" y=`"$($gy+36)`" font-size=`"22`" font-weight=`"700`" fill=`"#ffffff`" text-anchor=`"middle`">$($cells[$i].v)</text>"
    Add "<text x=`"$cx`" y=`"$($gy+60)`" class=`"l`" text-anchor=`"middle`">$($cells[$i].l)</text>"
}

# Bloco 4 — caminho de evolução
Add "<text x=`"24`" y=`"548`" class=`"l`">EVOLUTION PATH</text>"
$step = ($W - 48) / $ranks.Count
for ($i = 0; $i -lt $ranks.Count; $i++) {
    $cx = 24 + $step * $i + $step / 2; $bx0 = $cx - 20
    if ($i -lt $rankIndex) { $fill = "#2a2142"; $st = "#8b5cf6"; $tf = "#ffffff"; $sw = 1.5 }
    elseif ($i -eq $rankIndex) { $fill = "#3a2a66"; $st = "#c4a7ff"; $tf = "#ffffff"; $sw = 2.5 }
    else { $fill = "#181923"; $st = "#30324a"; $tf = "#4f5269"; $sw = 1 }
    if ($i -eq $rankIndex) { Add "<rect x=`"$($bx0-4)`" y=`"558`" width=`"48`" height=`"48`" rx=`"12`" fill=`"none`" stroke=`"#8b5cf6`" stroke-opacity=`"0.35`" stroke-width=`"3`"/>" }
    Add "<rect x=`"$bx0`" y=`"562`" width=`"40`" height=`"40`" rx=`"9`" fill=`"$fill`" stroke=`"$st`" stroke-width=`"$sw`"/>"
    Add "<text x=`"$cx`" y=`"588`" font-size=`"15`" font-weight=`"700`" fill=`"$tf`" text-anchor=`"middle`">$($ranks[$i])</text>"
    $iy = 620
    if ($i -lt $rankIndex) {
        Add "<path d=`"M$($cx-5) $iy l3.5 3.5 l6.5 -7`" fill=`"none`" stroke=`"#6fcf97`" stroke-width=`"2`" stroke-linecap=`"round`" stroke-linejoin=`"round`"/>"
    } elseif ($i -eq $rankIndex) {
        Add "<path d=`"M$cx $($iy-6) l5 5 l-5 5 l-5 -5 z`" fill=`"#c4a7ff`"/>"
    } else {
        Add "<rect x=`"$($cx-5)`" y=`"$($iy-2)`" width=`"10`" height=`"8`" rx=`"1.5`" fill=`"#4f5269`"/><path d=`"M$($cx-3) $($iy-2) v-2.5 a3 3 0 0 1 6 0 v2.5`" fill=`"none`" stroke=`"#4f5269`" stroke-width=`"1.6`"/>"
    }
}
Add "</svg>"

[void][IO.Directory]::CreateDirectory((Split-Path -Parent $svgPath))
$svg = $sb.ToString()
$oldSvg = if (Test-Path $svgPath) { [IO.File]::ReadAllText($svgPath, $utf8) } else { "" }
if ($svg -cne $oldSvg) { [IO.File]::WriteAllText($svgPath, $svg, $utf8) }

# ---- README: Códex ----
$rows = foreach ($b in $bosses) {
    $img = "<a href=`"docs/bestiario.md#$($b.slug)`"><img src=`"assets/images/bestiario/$($b.number)-$($b.slug).png`" width=`"56`" alt=`"$($b.monster)`" /></a>"
    if ($b.defeated) {
        "| $img | **$($b.monster)** | ✅ Derrotado | $($b.date) | $($b.company) | $($b.role) |"
    } elseif ($null -ne $nextBoss -and $b.number -eq $nextBoss.number) {
        "| $img | **$($b.monster)** | ⚔️ Em combate | — | — | $($b.role) |"
    } else {
        "| $img | $($b.monster) | 🔒 Bloqueado | — | — | $($b.role) |"
    }
}
$codex = [string]::Join("`n", @(
    "<!-- CODEX:START -->"
    "| Boss | Nome | Status | Data | Empresa | Cargo exercido |"
    "|:---:|---|---|---|---|---|"
) + $rows + @("<!-- CODEX:END -->"))
$readme = [regex]::Replace($readme, '(?s)<!-- CODEX:START -->.*?<!-- CODEX:END -->', $codex.Replace('$', '$$'))

# ---- README: atributos ----
# Agilidade = 13 meses em outras empresas + meses desde 10/2025.
$currentCompanyStart = Get-Date "2025-10-01"
$currentCompanyMonths = (($today.Year - $currentCompanyStart.Year) * 12) + ($today.Month - $currentCompanyStart.Month)
if ($today.Day -lt $currentCompanyStart.Day) { $currentCompanyMonths -= 1 }
$currentCompanyMonths = [Math]::Max(0, $currentCompanyMonths)
$attributes = [string]::Join("`n", @(
    '<!-- ATTRIBUTES:START -->'
    '```text'
    ("ATAQUE    [{0}] {1}" -f (MakeBar (Clamp100 (10 + ($formIndex + 1) * 12))), (Clamp100 (10 + ($formIndex + 1) * 12)))
    ("DEFESA    [{0}] {1}" -f (MakeBar (Clamp100 (8 + ($formIndex + 1) * 12))), (Clamp100 (8 + ($formIndex + 1) * 12)))
    ("VIDA      [{0}] {1}" -f (MakeBar (Clamp100 ($age * 2))), (Clamp100 ($age * 2)))
    ("AGILIDADE [{0}] {1}" -f (MakeBar (Clamp100 (13 + $currentCompanyMonths))), (Clamp100 (13 + $currentCompanyMonths)))
    '```'
    '<!-- ATTRIBUTES:END -->'
))
$readme = [regex]::Replace($readme, '(?s)<!-- ATTRIBUTES:START -->.*?<!-- ATTRIBUTES:END -->', $attributes.Replace('$', '$$'))

if ($readme -cne $originalReadme) { [IO.File]::WriteAllText($readmePath, $readme, $utf8) }
Write-Host "Status: level=$age xp=$xp rank=$rank forma=$($form.name) bosses=$slain commits=$($stats.commits) quests=$($stats.quests)"
