# Scrolls the Claude desktop chat to one of your messages, through Windows UI
# Automation (the accessibility interface screen readers use): no keys are sent.
#
# The chat only keeps the messages near its scroll position in the tree, so a
# message that is not there is searched for: the chat is scrolled to its top,
# "Load earlier messages" is pressed until every message is loaded, and the chat
# is then stepped down a page at a time until the message shows up.
#
# stdin: a first line "<nth> <count>" (or -Nth and -Count), then the message's
# opening words. Nth picks the nth of the Count messages
# that open with those words. -DryRun finds the message in what is on screen
# without moving anything. Prints "found", "notfound" or "nowindow"; exits 0 only
# once it scrolled (or, dry, found it).
param([switch]$DryRun, [int]$Nth = 1, [int]$Count = 1, [int]$MaxLoads = 40, [int]$MaxPages = 400)
function Log([string]$m) { [Console]::Error.WriteLine($m) }

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$AE = [Windows.Automation.AutomationElement]
$Scope = [Windows.Automation.TreeScope]
$ScrollP = [Windows.Automation.ScrollPattern]
$NoScroll = [Windows.Automation.ScrollAmount]::NoAmount

# The mod writes UTF-8; read it so, whatever the console's code page.
[Console]::InputEncoding = [Text.Encoding]::UTF8
$stdin = [Console]::In.ReadToEnd()
# The mod's first line is "<nth> <count>"; the rest is the words.
if ($stdin -match '^\s*(\d+) (\d+)\r?\n') {
  $Nth = [int]$Matches[1]
  $Count = [int]$Matches[2]
  $stdin = $stdin.Substring($Matches[0].Length)
}
$words = ($stdin -replace '\s+', ' ').Trim()
if ($words -eq '') { 'notfound'; exit 2 }

function Normalize([string]$s) { ($s -replace '\s+', ' ').Trim() }

# The chat announces each message to screen readers in a hidden text labelled
# "<who>: <its text>" ("You said: ...", "Claude replied: ...", or the same in the
# app's own language). Those texts, and the "Load earlier messages" button,
# carry this class whatever the language, so they are matched by it, not by words.
$Hidden = 'sr-only select-none'
$TextType = [Windows.Automation.ControlType]::Text
$ButtonType = [Windows.Automation.ControlType]::Button

# What one of your messages says, when $e is the hidden label of one; else $null.
function Get-Said($e) {
  $name = $e.Cached.Name
  if (-not $name) { return $null }
  if ($name.StartsWith('You said: ')) { return Normalize $name.Substring(10) }
  if ($e.Cached.ClassName -ne $Hidden -or $e.Cached.ControlType -ne $TextType) { return $null }
  $colon = $name.IndexOf(': ')
  # A short label before the colon, one that is not Claude's own.
  if ($colon -lt 1 -or $colon -gt 40 -or $name.Substring(0, $colon) -match 'Claude') { return $null }
  return Normalize $name.Substring($colon + 2)
}

# Every element's name, class, type and patterns in one cross-process call.
function Get-Elements($root) {
  $cache = New-Object Windows.Automation.CacheRequest
  $cache.Add($AE::NameProperty)
  $cache.Add($AE::ClassNameProperty)
  $cache.Add($AE::ControlTypeProperty)
  $cache.Add($AE::BoundingRectangleProperty)
  $cache.Add([Windows.Automation.ScrollItemPattern]::Pattern)
  $cache.Add([Windows.Automation.InvokePattern]::Pattern)
  $null = $cache.Push()
  try { return $root.FindAll($Scope::Descendants, [Windows.Automation.Condition]::TrueCondition) }
  finally { $cache.Pop() }
}

# The rows the message is announced by, top first.
function Find-Messages($elements) {
  @($elements | Where-Object { $said = Get-Said $_; $said -and $said.StartsWith($words) } |
    Sort-Object { $_.Cached.BoundingRectangle.Y })
}

function Find-LoadEarlier($elements) {
  foreach ($e in $elements) {
    if ($e.Cached.Name -eq 'Load earlier messages') { return $e }
    if ($e.Cached.ClassName -eq $Hidden -and $e.Cached.ControlType -eq $ButtonType) { return $e }
  }
  return $null
}

# The chat's scroll area: the nearest tall, scrollable ancestor of a message row.
function Find-Chat($elements) {
  $walker = [Windows.Automation.TreeWalker]::ControlViewWalker
  $row = $elements | Where-Object { Get-Said $_ } | Select-Object -First 1
  if (-not $row) { return $null }
  for ($e = $walker.GetParent($row); $e; $e = $walker.GetParent($e)) {
    $p = $null
    if ($e.TryGetCurrentPattern($ScrollP::Pattern, [ref]$p) -and $p.Current.VerticallyScrollable -and
        $e.Current.BoundingRectangle.Height -gt 200) { return $e }
  }
  return $null
}

function Land($row) {
  $scroll = $null
  if (-not $row.TryGetCachedPattern([Windows.Automation.ScrollItemPattern]::Pattern, [ref]$scroll)) { return $false }
  $scroll.ScrollIntoView()
  return $true
}

# Steps down the chat most of a screen at a time, by scroll position from 0 to
# 100, counting each matching row once, and lands on the nth. Page Down is not
# used: with the chat's content growing as it loads, it stopped after two pages.
function Search-Chat($chat, $scroll, [string]$what) {
  $seen = @{}
  $at = 0.0
  for ($page = 0; $page -lt $MaxPages; $page++) {
    $scroll.SetScrollPercent($ScrollP::NoScroll, [Math]::Min(100.0, $at))
    Start-Sleep -Milliseconds 250
    foreach ($row in Find-Messages (Get-Elements $chat)) {
      $id = ($row.GetRuntimeId() -join '.')
      if ($seen.ContainsKey($id)) { continue }
      $seen[$id] = $true
      if ($seen.Count -eq $Nth) {
        Log "$what : found on page $page at $([int]$at)%"
        if (Land $row) { return $true }
      }
    }
    if ($at -ge 100) { Log "$what : bottom after $page pages, $($seen.Count) matches"; return $false }
    # The view's height as a share of the chat's, in percent: step 80% of it.
    $at += [Math]::Max(0.5, $scroll.Current.VerticalViewSize * 0.8)
  }
  return $false
}

$windows = Get-Process -Name Claude -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 }
if (-not $windows) { 'nowindow'; exit 3 }

foreach ($window in $windows) {
  $root = $AE::FromHandle($window.MainWindowHandle)

  # The app builds its accessibility tree once a client first asks: wait for it.
  $elements = Get-Elements $root
  for ($i = 0; $i -lt 6 -and $elements.Count -lt 50; $i++) {
    Start-Sleep -Milliseconds 300
    $elements = Get-Elements $root
  }

  # A message no other one shares its opening with may be on screen already.
  $near = Find-Messages $elements
  if ($Count -le 1 -and $near.Count -gt 0) {
    if ($DryRun) { 'found'; exit 0 }
    if (Land $near[0]) { 'found'; exit 0 }
  }
  if ($DryRun) { continue }

  $chat = Find-Chat $elements
  if (-not $chat) { Log 'no chat scroll area'; continue }
  $scroll = $chat.GetCurrentPattern($ScrollP::Pattern)
  $was = $scroll.Current.VerticalScrollPercent

  # A message no other one shares its opening with is most often among those
  # already loaded: look there before loading the whole chat.
  if ($Count -le 1 -and (Search-Chat $chat $scroll 'loaded')) { 'found'; exit 0 }

  # Load every earlier message, from the chat's top.
  for ($i = 0; $i -lt $MaxLoads; $i++) {
    $scroll.SetScrollPercent($ScrollP::NoScroll, 0)
    Start-Sleep -Milliseconds 250
    $elements = Get-Elements $root
    # Loading stops once a message no other one shares its opening with shows up.
    if ($Count -le 1) {
      $hit = Find-Messages $elements
      if ($hit.Count -gt 0 -and (Land $hit[0])) { Log "load $i : found"; 'found'; exit 0 }
    }
    $more = Find-LoadEarlier $elements
    Log "load $i : button=$([bool]$more) elements=$($elements.Count)"
    if (-not $more) { break }
    $invoke = $null
    if (-not $more.TryGetCachedPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$invoke)) { Log 'no invoke pattern'; break }
    $before = $elements.Count
    # The button can go as it is pressed, once the chat loads on its own.
    try { $invoke.Invoke() } catch { Log "load $i : button went: $($_.Exception.Message)" }
    for ($w = 0; $w -lt 8; $w++) {
      Start-Sleep -Milliseconds 250
      if ((Get-Elements $root).Count -ne $before) { break }
    }
  }

  if (Search-Chat $chat $scroll 'all') { 'found'; exit 0 }

  # Not found: put the chat back where it was.
  $scroll.SetScrollPercent($ScrollP::NoScroll, [Math]::Min(100, [Math]::Max(0, $was)))
}
'notfound'; exit 1
