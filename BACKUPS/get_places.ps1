# Downloads real places for North Lebanon from OpenStreetMap (free)
# and writes places.csv, ready to import into the Supabase "locations" table.
# Run:  powershell -ExecutionPolicy Bypass -File get_places.ps1

param(
  [string]$Only = "",                  # e.g. "Cafe,Fuel,Supermarket" (empty = all)
  [string]$Out = "places.csv"
)

$onlyList = @($Only -split "," | ForEach-Object { $_.Trim() } | Where-Object { $_ })

$servers = @(
  "https://overpass-api.de/api/interpreter",
  "https://overpass.private.coffee/api/interpreter",
  "https://overpass.kumi.systems/api/interpreter",
  "https://overpass.openstreetmap.fr/api/interpreter"
)

# The service area is cut into 9 tiles (3 x 3) so each request is small and
# every area (Tripoli, Koura, Zgharta, Batroun...) gets its own share of places.
$tiles = @()
foreach ($i in 0..2) {
  foreach ($j in 0..2) {
    $s0 = [math]::Round(34.15 + $i * (0.40 / 3), 4); $n0 = [math]::Round(34.15 + ($i + 1) * (0.40 / 3), 4)
    $w0 = [math]::Round(35.55 + $j * 0.20, 4);       $e0 = [math]::Round(35.55 + ($j + 1) * 0.20, 4)
    $tiles += "$s0,$w0,$n0,$e0"
  }
}

$maxPerCategory = 400   # safety limit per category
$maxPerTile = 150

function Get-Overpass($query) {
  for ($attempt = 1; $attempt -le 8; $attempt++) {
    $server = $servers[($attempt - 1) % $servers.Count]
    try {
      $resp = Invoke-WebRequest -Uri $server -Method Post -Body @{ data = $query } `
        -UseBasicParsing -TimeoutSec 90 `
        -Headers @{ "User-Agent" = "OptiRoutesLeb-student-project" }
      $text = [System.Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray())
      return ($text | ConvertFrom-Json)
    } catch {
      Write-Host "    try $attempt on $($server.Split('/')[2]) failed: $($_.Exception.Message)"
      Start-Sleep -Seconds 10
    }
  }
  return $null
}

# category name in the app | OSM filters | max places
$categories = @(
  @{ name = "Restaurant";  filters = @('["amenity"="restaurant"]');                          max = 0 },
  @{ name = "Cafe";        filters = @('["amenity"="cafe"]');                                max = 0 },
  @{ name = "Pub & Bar";   filters = @('["amenity"="pub"]', '["amenity"="bar"]');            max = 0 },
  @{ name = "Hospital";    filters = @('["amenity"="hospital"]');                            max = 0 },
  @{ name = "Pharmacy";    filters = @('["amenity"="pharmacy"]');                            max = 0 },
  @{ name = "School";      filters = @('["amenity"="school"]');                              max = 0 },
  @{ name = "University";  filters = @('["amenity"="university"]', '["amenity"="college"]'); max = 0 },
  @{ name = "Church";      filters = @('["amenity"="place_of_worship"]["religion"="christian"]'); max = 0 },
  @{ name = "Mosque";      filters = @('["amenity"="place_of_worship"]["religion"="muslim"]');    max = 0 },
  @{ name = "Park";        filters = @('["leisure"="park"]', '["leisure"="playground"]');    max = 0 },
  @{ name = "Hotel";       filters = @('["tourism"="hotel"]');                               max = 0 },
  @{ name = "Fuel";        filters = @('["amenity"="fuel"]');                                max = 0 },
  @{ name = "Supermarket"; filters = @('["shop"="supermarket"]');                            max = 0 },
  @{ name = "Bakery";      filters = @('["shop"="bakery"]');                                 max = 0 },
  @{ name = "Bank";        filters = @('["amenity"="bank"]');                                max = 0 },
  @{ name = "Clinic";      filters = @('["amenity"="clinic"]', '["amenity"="doctors"]', '["amenity"="dentist"]'); max = 0 }
)

$rows = @()
$seen = @{}

foreach ($cat in $categories) {
  if ($onlyList.Count -gt 0 -and $onlyList -notcontains $cat.name) { continue }

  Write-Host "Downloading $($cat.name)..."

  $elements = @()
  $failedTiles = 0

  foreach ($tile in $tiles) {
    $parts = ""
    foreach ($f in $cat.filters) {
      $parts += "nwr$f[""name""]($tile);"
    }
    $query = "[out:json][timeout:60];($parts);out center $maxPerTile;"

    $json = Get-Overpass $query
    if ($json) { $elements += @($json.elements) } else { $failedTiles++ }
    Start-Sleep -Seconds 4
  }

  Write-Host "  found $($elements.Count) raw results"
  if ($failedTiles -gt 0) {
    Write-Host "  $($cat.name): $failedTiles of 9 areas failed (run again later for the rest)"
  }

  $added = 0
  foreach ($el in $elements) {
    if ($added -ge $maxPerCategory) { break }
    $tags = $el.tags
    $name = $tags.'name:en'
    if (-not $name) { $name = $tags.name }
    if (-not $name) { continue }

    if ($el.lat) { $lat = $el.lat; $lon = $el.lon }
    elseif ($el.center) { $lat = $el.center.lat; $lon = $el.center.lon }
    else { continue }

    $key = "$($cat.name)|$name|$([math]::Round($lat,3))|$([math]::Round($lon,3))"
    if ($seen.ContainsKey($key)) { continue }
    $seen[$key] = $true
    $added++

    $street = $tags.'addr:street'
    $city = $tags.'addr:city'
    $address = (@($street, $city) | Where-Object { $_ }) -join ", "

    $rows += [pscustomobject]@{
      name        = $name
      category    = $cat.name
      description = "$($cat.name) in North Lebanon"
      address     = $address
      latitude    = [math]::Round($lat, 6)
      longitude   = [math]::Round($lon, 6)
    }
  }

}

$csv = $rows | ConvertTo-Csv -NoTypeInformation
[System.IO.File]::WriteAllLines("$PWD\$Out", $csv, (New-Object System.Text.UTF8Encoding($false)))

Write-Host ""
Write-Host "Done: $($rows.Count) places saved to $PWD\$Out"
$rows | Group-Object category | ForEach-Object { Write-Host "  $($_.Name): $($_.Count)" }
