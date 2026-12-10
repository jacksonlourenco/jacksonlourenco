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
$W = 860
$c = @{
    bg = "#11121a"; panel = "#1a1b27"; stroke = "#2a2c3d"; text = "#d6d8e3"; muted = "#8a8da3"
    name = "#b794f6"; rank = "#7f9cff"; xp = "#8b5cf6"; track = "#2a2b3c"; hp = "#c2414b"; hpTrack = "#3a232a"
}
$sb = New-Object System.Text.StringBuilder
function Add([string]$s) { [void]$sb.AppendLine($s) }

$avatarUri = DataUri $form.image
$petUri = DataUri $profile.companion.image

# Layout do arsenal (chips com quebra de linha) — define a altura do card
$arsenalTop = 566; $chipH = 28; $chipGap = 8
$chips = @(); $cxPos = 24; $cyPos = $arsenalTop
foreach ($tool in @($profile.arsenal)) {
    $chipW = [Math]::Ceiling(32 + $tool.name.Length * 7.0)
    if ($cxPos + $chipW -gt $W - 24) { $cxPos = 24; $cyPos += $chipH + $chipGap }
    $chips += @{ x = $cxPos; y = $cyPos; w = $chipW; name = $tool.name; color = $tool.color }
    $cxPos += $chipW + $chipGap
}
$ey = $cyPos + $chipH + 36
$codexTop = $ey + 132; $rowH = 64; $rowGap = 8
$rowsTop = $codexTop + 26
$H = $rowsTop + $bosses.Count * ($rowH + $rowGap) - $rowGap + 24

Add "<svg xmlns=`"http://www.w3.org/2000/svg`" width=`"$W`" height=`"$H`" viewBox=`"0 0 $W $H`" role=`"img`" aria-label=`"Shinobi Status de $(Esc $profile.name)`">"
Add "<defs>"
Add "  <clipPath id=`"av`"><rect x=`"24`" y=`"24`" width=`"168`" height=`"168`" rx=`"12`"/></clipPath>"
Add "  <clipPath id=`"bs`"><rect x=`"24`" y=`"250`" width=`"168`" height=`"168`" rx=`"12`"/></clipPath>"
Add "  <linearGradient id=`"avbg`" x1=`"0`" y1=`"0`" x2=`"0`" y2=`"1`"><stop offset=`"0`" stop-color=`"#2b2045`"/><stop offset=`"1`" stop-color=`"#16151f`"/></linearGradient>"
Add "  <linearGradient id=`"xpg`" x1=`"0`" y1=`"0`" x2=`"1`" y2=`"0`"><stop offset=`"0`" stop-color=`"#7c4ddb`"/><stop offset=`"1`" stop-color=`"#a78bfa`"/></linearGradient>"
Add "  <filter id=`"gray`"><feColorMatrix type=`"saturate`" values=`"0`"/></filter>"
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
    # Selo de Raid completa
    $gold = "#e8b84a"; $goldLight = "#fff1bf"; $lastBoss = $bosses[$bosses.Count - 1]
    $scx = 108; $scy = 330; $bx = 212; $bEnd = $W - 24; $bW = $bEnd - $bx
    Add "<defs><radialGradient id=`"seal`" cx=`"0.4`" cy=`"0.35`" r=`"0.75`"><stop offset=`"0`" stop-color=`"#ffe08a`"/><stop offset=`"0.6`" stop-color=`"$gold`"/><stop offset=`"1`" stop-color=`"#9a6b1c`"/></radialGradient></defs>"
    Add "<text x=`"24`" y=`"238`" class=`"l`">RAID COMPLETA — LENDA</text>"
    Add "<rect x=`"24`" y=`"250`" width=`"168`" height=`"168`" rx=`"12`" fill=`"#1c1810`" stroke=`"#5c4820`"/>"
    # fitas
    Add "<path d=`"M$($scx-30) $($scy+30) l-14 48 l16 -8 l10 14 l12 -42 z`" fill=`"#7c3aed`"/>"
    Add "<path d=`"M$($scx+30) $($scy+30) l14 48 l-16 -8 l-10 14 l-12 -42 z`" fill=`"#6d28d9`"/>"
    # medalha com borda serrilhada
    $teeth = 24; $pts = for ($k = 0; $k -lt $teeth * 2; $k++) {
        $r = if ($k % 2 -eq 0) { 60 } else { 54 }; $a = [Math]::PI * $k / $teeth - [Math]::PI / 2
        [string]::Format([cultureinfo]::InvariantCulture, "{0:0.0},{1:0.0}", ($scx + $r * [Math]::Cos($a)), ($scy + $r * [Math]::Sin($a)))
    }
    Add "<polygon points=`"$($pts -join ' ')`" fill=`"url(#seal)`" stroke=`"#7a5414`" stroke-width=`"1.5`"/>"
    Add "<circle cx=`"$scx`" cy=`"$scy`" r=`"44`" fill=`"none`" stroke=`"$goldLight`" stroke-opacity=`"0.7`" stroke-width=`"1.5`" stroke-dasharray=`"3 3`"/>"
    $star = for ($k = 0; $k -lt 10; $k++) {
        $r = if ($k % 2 -eq 0) { 24 } else { 10 }; $a = [Math]::PI * $k / 5 - [Math]::PI / 2
        [string]::Format([cultureinfo]::InvariantCulture, "{0:0.0},{1:0.0}", ($scx + $r * [Math]::Cos($a)), ($scy - 8 + $r * [Math]::Sin($a)))
    }
    Add "<polygon points=`"$($star -join ' ')`" fill=`"$goldLight`" stroke=`"#7a5414`" stroke-width=`"1`"/>"
    Add "<text x=`"$scx`" y=`"$($scy+30)`" font-size=`"13`" font-weight=`"800`" fill=`"#4a3008`" text-anchor=`"middle`">$("{0}/{0}" -f $bosses.Count)</text>"
    # texto à direita
    Add "<text x=`"$bx`" y=`"284`" font-size=`"26`" font-weight=`"700`" fill=`"$gold`" letter-spacing=`"1`">RAID COMPLETA</text>"
    Add "<text x=`"$bx`" y=`"312`" font-size=`"14`" class=`"t`">Todos os <tspan font-weight=`"700`" fill=`"#ffffff`">$($bosses.Count) bosses</tspan> derrotados · forma final <tspan font-weight=`"700`" fill=`"$($c.name)`">$(Esc $form.name)</tspan></text>"
    Add "<text x=`"$bx`" y=`"348`" class=`"l`">CAREER PROGRESS</text>"
    Add "<text x=`"$bEnd`" y=`"348`" font-size=`"13`" fill=`"$gold`" text-anchor=`"end`" font-weight=`"600`">100%</text>"
    Add "<rect x=`"$bx`" y=`"358`" width=`"$bW`" height=`"12`" rx=`"6`" fill=`"$gold`"/>"
    $lastInfo = @($lastBoss.role, $lastBoss.date, $lastBoss.company) | Where-Object { $_ }
    Add "<text x=`"$bx`" y=`"396`" font-size=`"13`" class=`"t`">Último boss: $(Esc $lastBoss.monster) · $(Esc ($lastInfo -join ' · '))</text>"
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

# Bloco 4 — arsenal técnico
Add "<text x=`"24`" y=`"$($arsenalTop-14)`" class=`"l`">ARSENAL</text>"
foreach ($chip in $chips) {
    Add "<rect x=`"$($chip.x)`" y=`"$($chip.y)`" width=`"$($chip.w)`" height=`"$chipH`" rx=`"8`" fill=`"$($c.panel)`" stroke=`"$($c.stroke)`"/>"
    Add "<circle cx=`"$($chip.x+14)`" cy=`"$($chip.y+$chipH/2)`" r=`"4.5`" fill=`"$($chip.color)`"/>"
    Add "<text x=`"$($chip.x+26)`" y=`"$($chip.y+18.5)`" font-size=`"12`" font-weight=`"600`" class=`"t`">$(Esc $chip.name)</text>"
}

# Bloco 5 — caminho de evolução
Add "<text x=`"24`" y=`"$ey`" class=`"l`">EVOLUTION PATH</text>"
$step = ($W - 48) / $ranks.Count
for ($i = 0; $i -lt $ranks.Count; $i++) {
    $cx = 24 + $step * $i + $step / 2; $bx0 = $cx - 20
    if ($i -lt $rankIndex) { $fill = "#2a2142"; $st = "#8b5cf6"; $tf = "#ffffff"; $sw = 1.5 }
    elseif ($i -eq $rankIndex) { $fill = "#3a2a66"; $st = "#c4a7ff"; $tf = "#ffffff"; $sw = 2.5 }
    else { $fill = "#181923"; $st = "#30324a"; $tf = "#4f5269"; $sw = 1 }
    if ($i -eq $rankIndex) { Add "<rect x=`"$($bx0-4)`" y=`"$($ey+10)`" width=`"48`" height=`"48`" rx=`"12`" fill=`"none`" stroke=`"#8b5cf6`" stroke-opacity=`"0.35`" stroke-width=`"3`"/>" }
    Add "<rect x=`"$bx0`" y=`"$($ey+14)`" width=`"40`" height=`"40`" rx=`"9`" fill=`"$fill`" stroke=`"$st`" stroke-width=`"$sw`"/>"
    Add "<text x=`"$cx`" y=`"$($ey+40)`" font-size=`"15`" font-weight=`"700`" fill=`"$tf`" text-anchor=`"middle`">$($ranks[$i])</text>"
    $iy = $ey + 72
    if ($i -lt $rankIndex) {
        Add "<path d=`"M$($cx-5) $iy l3.5 3.5 l6.5 -7`" fill=`"none`" stroke=`"#6fcf97`" stroke-width=`"2`" stroke-linecap=`"round`" stroke-linejoin=`"round`"/>"
    } elseif ($i -eq $rankIndex) {
        Add "<path d=`"M$cx $($iy-6) l5 5 l-5 5 l-5 -5 z`" fill=`"#c4a7ff`"/>"
    } else {
        Add "<rect x=`"$($cx-5)`" y=`"$($iy-2)`" width=`"10`" height=`"8`" rx=`"1.5`" fill=`"#4f5269`"/><path d=`"M$($cx-3) $($iy-2) v-2.5 a3 3 0 0 1 6 0 v2.5`" fill=`"none`" stroke=`"#4f5269`" stroke-width=`"1.6`"/>"
    }
}
# Bloco 6 — Codex (histórico de bosses)
$colDate = 112; $colCompany = 232; $colRole = 452
Add "<text x=`"24`" y=`"$($codexTop-12)`" class=`"l`">CODEX</text>"
Add "<text x=`"$colDate`" y=`"$($codexTop+10)`" class=`"l`" font-size=`"11`">DATA</text>"
Add "<text x=`"$colCompany`" y=`"$($codexTop+10)`" class=`"l`" font-size=`"11`">EMPRESA</text>"
Add "<text x=`"$colRole`" y=`"$($codexTop+10)`" class=`"l`" font-size=`"11`">CARGO EXERCIDO</text>"
for ($i = 0; $i -lt $bosses.Count; $i++) {
    $b = $bosses[$i]
    $ry = $rowsTop + $i * ($rowH + $rowGap); $mid = $ry + $rowH / 2 + 5
    $isCurrent = ($null -ne $nextBoss -and $b.number -eq $nextBoss.number)
    $defeated = ($i -lt $slain)
    $rowStroke = if ($isCurrent) { "#8b5cf6" } else { $c.stroke }
    $rowFill = if ($isCurrent) { "#211c33" } else { $c.panel }
    $op = if ($defeated -or $isCurrent) { "1" } else { "0.4" }
    $thumb = DataUri ("assets/images/bestiario/thumbs/{0}-{1}.png" -f $b.number, $b.slug)
    $imgFilter = if ($defeated) { " filter=`"url(#gray)`"" } else { "" }
    Add "<rect x=`"24`" y=`"$ry`" width=`"$($W-48)`" height=`"$rowH`" rx=`"10`" fill=`"$rowFill`" stroke=`"$rowStroke`"/>"
    Add "<clipPath id=`"cx$i`"><rect x=`"34`" y=`"$($ry+6)`" width=`"52`" height=`"52`" rx=`"8`"/></clipPath>"
    Add "<rect x=`"34`" y=`"$($ry+6)`" width=`"52`" height=`"52`" rx=`"8`" fill=`"#14151e`"/>"
    Add "<g opacity=`"$op`"><image href=`"$thumb`" x=`"34`" y=`"$($ry+6)`" width=`"52`" height=`"52`" clip-path=`"url(#cx$i)`"$imgFilter/></g>"
    $date = if ($b.date) { $b.date } else { "—" }
    $company = if ($b.company) { $b.company } else { "—" }
    $tc = if ($defeated -or $isCurrent) { $c.text } else { "#5a5d75" }
    Add "<text x=`"$colDate`" y=`"$mid`" font-size=`"14`" fill=`"$tc`">$(Esc $date)</text>"
    Add "<text x=`"$colCompany`" y=`"$mid`" font-size=`"14`" font-weight=`"600`" fill=`"$(if ($defeated) { '#ffffff' } else { $tc })`">$(Esc $company)</text>"
    $roleFill = if ($isCurrent) { $c.name } elseif ($defeated) { $c.text } else { $tc }
    Add "<text x=`"$colRole`" y=`"$mid`" font-size=`"14`" fill=`"$roleFill`">$(Esc $b.role)</text>"
    if ($isCurrent) {
        Add "<rect x=`"$($W-140)`" y=`"$($ry+20)`" width=`"104`" height=`"24`" rx=`"12`" fill=`"#3a2a66`" stroke=`"#8b5cf6`"/>"
        Add "<text x=`"$($W-88)`" y=`"$($ry+36)`" font-size=`"11`" font-weight=`"700`" fill=`"#c4a7ff`" text-anchor=`"middle`" letter-spacing=`"1`">EM COMBATE</text>"
    } elseif (!$defeated) {
        $lx = $W - 52; $ly = $ry + 30
        Add "<rect x=`"$($lx-6)`" y=`"$ly`" width=`"12`" height=`"10`" rx=`"2`" fill=`"#4f5269`"/><path d=`"M$($lx-3.5) $ly v-3 a3.5 3.5 0 0 1 7 0 v3`" fill=`"none`" stroke=`"#4f5269`" stroke-width=`"1.8`"/>"
    }
}
Add "</svg>"

[void][IO.Directory]::CreateDirectory((Split-Path -Parent $svgPath))
$svg = $sb.ToString()
$oldSvg = if (Test-Path $svgPath) { [IO.File]::ReadAllText($svgPath, $utf8) } else { "" }
if ($svg -cne $oldSvg) { [IO.File]::WriteAllText($svgPath, $svg, $utf8) }

# ---- README: versão do card na URL (evita cache antigo do GitHub) ----
$sha = [Security.Cryptography.SHA1]::Create()
$hash = ([BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($svg))) -replace '-', '').Substring(0, 10).ToLower()
$readme = [regex]::Replace($readme, 'assets/status/shinobi-status\.svg(\?v=[0-9a-f]+)?', "assets/status/shinobi-status.svg?v=$hash")

if ($readme -cne $originalReadme) { [IO.File]::WriteAllText($readmePath, $readme, $utf8) }
Write-Host "Status: level=$age xp=$xp rank=$rank forma=$($form.name) bosses=$slain commits=$($stats.commits) quests=$($stats.quests)"
