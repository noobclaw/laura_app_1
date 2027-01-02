# Run in Windows PowerShell 5.1 or PowerShell 7. No SDK required.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
function Require-Panlio($ok,[string]$message) {
    if (-not $ok) { throw "Panlio audit failed - $message" }
}
function Read-Source([string]$file) {
    return [IO.File]::ReadAllText((Resolve-Path -LiteralPath $file).Path,[Text.UTF8Encoding]::new($false,$true))
}
function Read-AppleKeys([string]$path) {
    $lines = (Read-Source $path) -split '\r?\n' | Where-Object { $_.Trim() }
    $keys = foreach ($line in $lines) {
        Require-Panlio ($line -cmatch '^"([a-zA-Z0-9_]+)"\s*=\s*"((?:[^"\\]|\\.)+)";$') "$path invalid entry $line"
        $Matches[1]
    }
    return $keys
}
function Check-KeySet($expected,$actual,$label) {
    $unique = @($actual | Sort-Object -Unique -CaseSensitive)
    Require-Panlio ($unique.Count -eq $actual.Count) "duplicate keys in $label"
    $difference = @(Compare-Object -ReferenceObject $expected -DifferenceObject $unique -CaseSensitive)
    Require-Panlio ($difference.Count -eq 0) "keys in $label differ - $($difference | Out-String)"
}
function Check-Png([string]$path,[int]$size) {
    $bytes = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $path).Path)
    Require-Panlio ([BitConverter]::ToString($bytes,0,8) -eq '89-50-4E-47-0D-0A-1A-0A') "$path PNG"
    foreach ($offset in 16,20) {
        $n = [Net.IPAddress]::NetworkToHostOrder([BitConverter]::ToInt32($bytes,$offset))
        Require-Panlio ($n -eq $size) "$path expected $size got $n"
    }
    Require-Panlio ($bytes[24] -eq 8 -and $bytes[25] -eq 2) "$path must be opaque 24-bit RGB"
    $offset = 8
    do {
        $length = [Net.IPAddress]::NetworkToHostOrder([BitConverter]::ToInt32($bytes,$offset))
        $type = [Text.Encoding]::ASCII.GetString($bytes,$offset+4,4)
        Require-Panlio ($type -cne 'tRNS' -and $length -ge 0) "$path invalid or transparent PNG chunk"
        $offset += $length + 12
    } while ($offset -lt $bytes.Length)
    Require-Panlio ($offset -eq $bytes.Length -and $type -ceq 'IEND') "$path incomplete PNG"
}
function Check-Delimiters([string]$code,[string]$file) {
    # Exclude strings, character literals and comments before checking nesting.
    $pattern = '(?s)""".*?"""|#"[^\r\n]*?"#|"(?:\\.|[^"\\\r\n])*"|''(?:\\.|[^''\\\r\n])*''|//[^\n]*|/\*.*?\*/'
    $bare = [regex]::Replace($code,$pattern,'')
    Require-Panlio ($bare -notmatch '"|/\*|\*/') "$file unterminated literal or comment"
    $stack = [Collections.Generic.Stack[char]]::new()
    $pairs = @{')'='(';']'='[';'}'='{'}
    foreach ($hit in [regex]::Matches($bare,'[(){}\[\]]')) {
        $token = $hit.Value
        if ($pairs.ContainsKey($token)) {
            Require-Panlio ($stack.Count -gt 0 -and $stack.Pop() -eq $pairs[$token]) "$file unexpected $token"
        } else { $stack.Push($token) }
    }
    Require-Panlio ($stack.Count -eq 0) "$file unclosed delimiter"
}
Push-Location $PSScriptRoot
try {
    $ios = 'ios/Panlio'
    $main = 'android/app/src/main'
    $res = "$main/res"
    $locales = [ordered]@{en='';'zh-Hant'='-zh-rTW';'zh-Hans'='-zh-rCN';ja='-ja';ko='-ko';de='-de';fr='-fr';es='-es';'pt-BR'='-pt-rBR';it='-it'}
    $baseKeys = @(Read-AppleKeys "$ios/en.lproj/Localizable.strings")
    $project = Read-Source ios/project.yml
    Require-Panlio ([regex]::Matches($project,'TARGETED_DEVICE_FAMILY: "1"').Count -eq 2) 'project and target phone settings'
    Require-Panlio ($project.Contains('PRODUCT_BUNDLE_IDENTIFIER: com.lauraco.panlio') -and !$project.Contains('packages:')) 'app identifier or third party packages'
    Require-Panlio ($project.Contains('../shared/merge_test_vectors.json') -and $project.Contains('../shared/ingredient_catalog.json') -and $project.Contains('../shared/starter_recipes.json')) 'Xcode resource paths'
    $plistKeys = @('CFBundleDisplayName','NSCameraUsageDescription','NSPhotoLibraryUsageDescription')
    Require-Panlio ($baseKeys.Count -ge 70) 'incomplete base language'
    foreach ($entry in $locales.GetEnumerator()) {
        $folder = "$ios/$($entry.Key).lproj"
        Check-KeySet $baseKeys @(Read-AppleKeys "$folder/Localizable.strings") $folder
        Check-KeySet $plistKeys @(Read-AppleKeys "$folder/InfoPlist.strings") "$folder/InfoPlist"
        $file = "$res/values$($entry.Value)/strings.xml"
        [xml]$xml = Read-Source $file
        $apple = Read-Source "$folder/Localizable.strings"
        Require-Panlio ($apple -match '(?m)^"trial" = ".*%@.*";') "$folder trial price placeholder"
        Require-Panlio ($xml.SelectSingleNode('/resources/string[@name="trial"]').InnerText.Contains('%1$s')) "$file trial price placeholder"
        foreach ($format in 'minutes','serves','more') {
            Require-Panlio ($apple -match ('(?m)^"'+$format+'" = ".*\{n\}.*";')) "$folder missing quantity placeholder $format"
            Require-Panlio ($xml.SelectSingleNode("/resources/string[@name='$format']").InnerText.Contains('{n}')) "$file missing quantity placeholder $format"
        }
        $keys = foreach ($string in $xml.resources.string) {
            Require-Panlio (![string]::IsNullOrWhiteSpace($string.InnerText)) "empty entry $file"
            $string.name
        }
        Check-KeySet $baseKeys $keys $file
        Require-Panlio ((Read-Source "$folder/Localizable.strings") -match '(?m)^"legal" = ".*24.*Apple ID|^"legal" = ".*Apple ID.*24') "$folder renewal disclosure"
        Require-Panlio ($xml.SelectSingleNode('/resources/string[@name="legal"]').InnerText -match 'Google Play.*24') "$file renewal disclosure"
    }
    Write-Output "10 locales x $($baseKeys.Count) matching UI keys per platform, 10 x 3 InfoPlist keys"
    [xml]$manifest = Read-Source "$main/AndroidManifest.xml"
    $a = 'http://schemas.android.com/apk/res/android'
    $tools = 'http://schemas.android.com/tools'
    $nodes = $manifest.SelectNodes('/manifest/*[starts-with(local-name(),"uses-permission")]')
    $allowed = @('com.android.vending.BILLING','android.permission.CAMERA','android.permission.INTERNET')
    $grants = foreach ($permission in $nodes) {
        if ($permission.GetAttribute('node',$tools) -ne 'remove') { $permission.GetAttribute('name',$a) }
    }
    Check-KeySet $allowed $grants 'Android permissions'
    foreach ($denied in 'android.permission.ACCESS_NETWORK_STATE','com.google.android.gms.permission.AD_ID') {
        Require-Panlio (@($nodes | Where-Object { $_.GetAttribute('name',$a) -eq $denied -and $_.GetAttribute('node',$tools) -eq 'remove' }).Count -eq 1) "$denied removal"
    }
    foreach ($path in "$ios/Info.plist","$ios/PrivacyInfo.xcprivacy","$res/xml/files.xml") {
        [xml]$parsed = Read-Source $path
        Require-Panlio ($null -ne $parsed.DocumentElement) $path
    }
    [xml]$info = Read-Source "$ios/Info.plist"
    Require-Panlio ($info.SelectSingleNode('//key[.="UIDeviceFamily"]/following-sibling::*[1]').InnerText -eq '1') 'UIDeviceFamily'
    Require-Panlio ($info.SelectSingleNode('//key[.="UISupportedInterfaceOrientations"]/following-sibling::*[1]').InnerText -eq 'UIInterfaceOrientationPortrait') 'portrait only'
    Require-Panlio ($info.SelectSingleNode('//key[.="ITSAppUsesNonExemptEncryption"]/following-sibling::*[1]').Name -eq 'false') 'encryption declaration'
    Require-Panlio (@(Get-ChildItem "$ios/Assets.xcassets",$res -Recurse -File -Filter '*.png').Count -eq 23) 'icon count'
    foreach ($set in 'AppIcon.appiconset','panlio_brand.imageset') {
        $dir = "$ios/Assets.xcassets/$set"
        $catalog = Read-Source "$dir/Contents.json" | ConvertFrom-Json
        $sizes = foreach ($icon in $catalog.images) {
            $points = if ($set -eq 'AppIcon.appiconset') { [int]($icon.size.Split('x')[0]) } else { 96 }
            $px = $points * [int]$icon.scale.TrimEnd('x')
            Check-Png "$dir/$($icon.filename)" $px
            $px
        }
        $expected = if ($set -eq 'AppIcon.appiconset') { 40,60,58,87,80,120,120,180,1024 } else { 96,192,288 }
        Require-Panlio (@(Compare-Object $expected $sizes).Count -eq 0) "incorrect sizes $set"
    }
    foreach ($pair in @{mdpi=48;hdpi=72;xhdpi=96;xxhdpi=144;xxxhdpi=192}.GetEnumerator()) {
        foreach ($name in 'ic_launcher','ic_launcher_round') {
            Check-Png "$res/mipmap-$($pair.Key)/$name.png" $pair.Value
        }
    }
    foreach ($font in 'inter500.ttf','inter700.ttf') {
        $hash = (Get-FileHash "shared_fonts/$font").Hash
        foreach ($dest in "$ios/$font","$res/font/$font") {
            Require-Panlio ((Get-FileHash $dest).Hash -eq $hash) "font mismatch $dest"
        }
    }
    Check-Png "$res/drawable-nodpi/panlio_brand.png" 288
    Write-Output '23 PNG dimensions and opacity, 4 font hashes and permission allowlist passed'
    $sources = @(Get-ChildItem ios/Panlio,ios/PanlioTests,android/app/src,android/*.kts,android/app/*.kts -Recurse -File |
        Where-Object { $_.Extension -in '.swift','.kt','.kts','.strings','.xml','.plist' })
    foreach ($file in $sources) {
        $code = Read-Source $file.FullName
        if ($file.Name -ne 'PanlioTests.kt') {
            Require-Panlio ($code -notmatch 'pro\.(?:monthly|lifetime)\b') "retired product ID in $file"
        }
        Require-Panlio ($code -notmatch '(?:\$(?![0-9](?:\D|$))\s*\d+|\$\d+[.,]\d{2}\b|[\u00a3\u20ac\u00a5\u20a9\u20b9]\s*\d+(?:[.,]\d+)?|\d+[.,]\d{2}\s*(?:USD|EUR|GBP|[$\u00a3\u20ac\u00a5\u20a9\u20b9]))') "literal price in $file"
        Require-Panlio ($code -notmatch '(?:[" >]|^)\$\d(?:[" <]|$)' -or $file.Extension -eq '.swift') "literal dollar amount in $file"
        Require-Panlio ($code -notmatch '"\$\d"') "single digit dollar price in $file"
        if ($file.Extension -eq '.xml') { [xml]$checkedXml = $code }
        if ($file.Extension -in '.kt','.kts','.swift') {
            Check-Delimiters $code $file.Name
            if ($file.BaseName -notin 'SubscriptionStore','SettingsView','PaywallView') {
                Require-Panlio ($code -notmatch '\.purchase\(\)|\.launchBillingFlow\(|\.buy\(') "purchase outside of paywall or store in $file"
            }
            foreach ($m in [regex]::Matches($code,'R\.string\.(\w+)|\bt\("(\w+)"\)')) {
                $key = $m.Groups[1].Value + $m.Groups[2].Value
                Require-Panlio ($baseKeys -ccontains $key) "unknown key $key in $file"
            }
        }
    }
    $app = Read-Source "$ios/PanlioApp.swift"
    Require-Panlio ($app.Contains('var errorKey: String?') -and $app -notmatch '\bcatch\s*\{\s*error\s*=') 'Swift implicit error shadowing'
    foreach ($path in 'shared/starter_recipes.json','shared/ingredient_catalog.json') {
        Require-Panlio ((Read-Source $path) -notmatch '[$\u20ac\u00a3\u00a5]\s*\d') "literal price in $path"
    }
    $recipes = Read-Source shared/starter_recipes.json | ConvertFrom-Json
    $catalog = Read-Source shared/ingredient_catalog.json | ConvertFrom-Json
    $vectors = Read-Source shared/merge_test_vectors.json | ConvertFrom-Json
    $config = Read-Source ios/Panlio.storekit | ConvertFrom-Json
    Require-Panlio ($recipes.Count -eq 36 -and @($recipes.id | Sort-Object -Unique).Count -eq 36) 'starter count'
    Require-Panlio (($recipes[0..2].title -join '|') -ceq 'Lemon Garlic Roast Chicken|Mediterranean Chickpea Skillet|Roasted Tomato & Herb Pasta') 'starter order'
    Check-KeySet @('Breakfast','Lunch','Dinner','Quick 20-Min','Budget Staples','Batch Prep') @($recipes.category | Sort-Object -Unique) 'starter categories'
    foreach ($r in $recipes) {
        Require-Panlio ($r.title -and $r.ingredients.Count -ge 3 -and $r.directions.Count -ge 2 -and $r.servings -ge 1 -and $r.prepMinutes -ge 0 -and $r.cookMinutes -ge 0 -and $r.adaptedFrom) "incomplete recipe $($r.title)"
        foreach ($gear in $r.equipment) {
            Require-Panlio ($gear -in 'stovetop','oven','air_fryer','microwave','slow_cooker','instant_pot','blender','grill','one_pot') "equipment $gear"
        }
    }
    $minimum = @{stovetop=1;oven=1;air_fryer=4;microwave=3;slow_cooker=3;instant_pot=3;blender=3;grill=3;one_pot=6}
    foreach ($gear in $minimum.Keys) {
        $count = @($recipes | Where-Object { $_.equipment -contains $gear }).Count
        Require-Panlio ($count -ge $minimum[$gear]) "not enough $gear recipes"
    }
    Require-Panlio (@($recipes.title | Sort-Object -Unique).Count -eq 36) 'unique recipe titles'
    foreach ($r in $recipes) {
        Check-KeySet @($locales.Keys) @($r.titles.PSObject.Properties.Name) "starter titles $($r.id)"
        Require-Panlio ($r.adaptedFrom -eq 'Panlio' -and ($r.ingredients -join ' ') -notmatch 'salt pork|onion juice|table butter') "starter provenance $($r.id)"
        Require-Panlio (@($r.ingredients | Sort-Object -Unique).Count -eq $r.ingredients.Count) "duplicate ingredient in $($r.id)"
    }
    Require-Panlio (@($recipes[0..2] | Where-Object { $_.allergenTags -contains 'milk' }).Count -eq 0) 'dairy in demo'
    Require-Panlio (@($recipes | Where-Object { $_.allergenTags -notcontains 'milk' }).Count -ge 12) 'dairy-free count'
    Require-Panlio (@($recipes | Where-Object { $_.allergenTags -notcontains 'wheat' -and ($_.ingredients -join ' ') -notmatch 'oat|barley|rye|miso|soy sauce|tamari' }).Count -ge 10) 'gluten-free candidates'
    foreach ($tag in 'fish','shellfish','peanuts','tree_nuts','soy') {
        Require-Panlio (@($recipes | Where-Object { $_.allergenTags -contains $tag }).Count -gt 0) "missing $tag recipe"
    }
    foreach ($lang in $locales.Keys) {
        Check-KeySet @($catalog.unitNames.en.PSObject.Properties.Name) @($catalog.unitNames.$lang.PSObject.Properties.Name) "unit names $lang"
        Check-KeySet @($catalog.displayNames.en.PSObject.Properties.Name) @($catalog.displayNames.$lang.PSObject.Properties.Name) "demo groceries $lang"
    }
    foreach ($unit in @($catalog.unitAliases.PSObject.Properties.Value | Sort-Object -Unique)) {
        Require-Panlio ($unit -in $catalog.unitNames.en.PSObject.Properties.Name) "missing culinary unit $unit"
    }
    Require-Panlio ($vectors.culinary.Count -ge 10) 'culinary vectors'
    Write-Output 'Modern recipe and equipment coverage, localized units and zero literal UI prices passed'
    $aliases = @($catalog.unitAliases.PSObject.Properties).Count
    Require-Panlio ($catalog.ingredients.Count -ge 500 -and $aliases -ge 150) 'catalog size'
    Require-Panlio (@($catalog.ingredients.name | Sort-Object -Unique).Count -eq $catalog.ingredients.Count) 'duplicate ingredients'
    Check-KeySet ('produce meat_seafood dairy_eggs bakery pantry_staples grains_pasta canned_jarred spices_herbs oils_condiments frozen baking beverages household other'.Split(' ')) @($catalog.ingredients.aisle | Sort-Object -Unique) 'aisles'
    Require-Panlio ($vectors.html.Count -ge 4 -and [Convert]::FromBase64String($vectors.archive).Length -gt 1000) 'import fixtures'
    Add-Type -AssemblyName System.IO.Compression
    $archive = [IO.Compression.ZipArchive]::new([IO.MemoryStream]::new([Convert]::FromBase64String($vectors.archive)))
    $titles = @{}
    $bad = 0
    try {
        foreach ($entry in $archive.Entries) {
            Require-Panlio ($entry.Name.EndsWith('.paprikarecipe')) 'Paprika member extension'
            $reader = $null
            try {
                $gzip = [IO.Compression.GZipStream]::new($entry.Open(),[IO.Compression.CompressionMode]::Decompress)
                $reader = [IO.StreamReader]::new($gzip)
                $recipe = $reader.ReadToEnd() | ConvertFrom-Json
                if (!$recipe.name -or !$recipe.ingredients -or !$recipe.directions) { throw 'invalid recipe' }
                $titles[$recipe.name] = $true
            } catch { $bad++ } finally { if ($null -ne $reader) { $reader.Dispose() } }
        }
        $total = $archive.Entries.Count
        $imported = [Math]::Min($titles.Count,10)
        $counts = @($imported,($total-$bad-$imported),$bad,$total)
        Require-Panlio ($titles.Count -eq 12 -and ($counts -join ',') -eq ($vectors.counts -join ',')) 'archive accounting'
        Write-Output "Archive verified - $imported imported, $($counts[1]) skipped, $bad failed of $total"
    } finally { $archive.Dispose() }
    $annual = 'com.lauraco.panlio.pro.annual'
    Require-Panlio ($config.products.Count -eq 0 -and $config.nonRenewingSubscriptions.Count -eq 0) 'only auto-renewable products allowed'
    Require-Panlio ($config.subscriptionGroups.Count -eq 1 -and $config.subscriptionGroups[0].subscriptions.Count -eq 1) 'one subscription group and one plan required'
    $plan = $config.subscriptionGroups[0].subscriptions[0]
    Require-Panlio ($plan.type -ceq 'RecurringSubscription' -and $plan.recurringSubscriptionPeriod -ceq 'P1Y') 'annual subscription period'
    $intro = $plan.introductoryOffer
    Require-Panlio ($intro.paymentMode -ceq 'free' -and $intro.numberOfPeriods -eq 1 -and $intro.subscriptionPeriod -cin 'P1W','P7D') 'seven-day free trial'
    Check-KeySet @($annual) $vectors.products 'annual-only billing fixture'
    $ids = @($config.subscriptionGroups[0].subscriptions.productID)
    Check-KeySet $vectors.products $ids 'StoreKit product IDs'
    Write-Output "36 starters, $($catalog.ingredients.Count) ingredients, $aliases unit aliases, migration and billing fixtures"
    $android = "$main/java/com/lauraco/panlio"
    foreach ($key in 'monthly','lifetime','per_month','once','unlock','no_renew') {
        Require-Panlio ($baseKeys -notcontains $key) "retired paywall key $key"
    }
    $swiftStore = Read-Source "$ios/SubscriptionStore.swift"
    $playStore = Read-Source "$android/SubscriptionStore.kt"
    Require-Panlio ($swiftStore.Contains($annual) -and $swiftStore -match 'case\s+annual\s*\r?\n' -and $swiftStore -notmatch '\b(monthly|lifetime)\b') 'annual-only StoreKit tier'
    Require-Panlio ($playStore.Contains($annual) -and $playStore -match 'enum class Tier\s*\{\s*annual\s*;' -and $playStore -notmatch '\b(monthly|lifetime|INAPP)\b') 'annual-only Play tier'
    $swiftWall = Read-Source "$ios/PaywallView.swift"
    $playWall = Read-Source "$android/SettingsView.kt"
    foreach ($token in 'Tier.annual','Tier.allCases','displayPrice','store.eligible','"legal"','"restore"','"manage"','"free_plan"','"terms"','"privacy"') {
        Require-Panlio ($swiftWall.Contains($token)) "missing iOS paywall element $token"
    }
    foreach ($token in 'Tier.annual','Tier.entries','store.price','store.eligible','"legal"','"restore"','"manage"','"free_plan"','"terms"','"privacy"') {
        Require-Panlio ($playWall.Contains($token)) "missing Play paywall element $token"
    }
    foreach ($store in "$ios/SubscriptionStore.swift","$android/SubscriptionStore.kt") {
        $code = Read-Source $store
        $terms = if ($store.EndsWith('.swift')) {
            'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/'
        } else {
            Require-Panlio (!$code.Contains('stdeula/')) 'Apple terms on Android'
            'https://play.google.com/about/play-terms/'
        }
        foreach ($url in 'https://256btc.com/privacy/',$terms) {
            Require-Panlio ($code.Contains($url)) "missing legal link in $store"
        }
    }
    foreach ($test in 'ios/PanlioTests/PanlioTests.swift','android/app/src/test/java/com/lauraco/panlio/PanlioTests.kt') {
        $body = Read-Source $test
        foreach ($name in 'testCulinaryUnits','testProRowPrice','testKitchenRoundTrip','testLocalizedCatalogAndLegacySnapshot') {
            Require-Panlio ($body.Contains($name)) "$test missing $name"
        }
        foreach ($n in 1..17) { Require-Panlio ($body.Contains(('testTC{0:D2}' -f $n))) "$test missing TC-$n" }
    }
    foreach ($file in 'workflows/panlio-ci.yml','workflows/panlio-testflight.yml') {
        $source = Read-Source $file
        Require-Panlio ($source.Contains("github.repository == 'noobclaw/laura_app_1'") -and $source.Contains("refs/heads/app/panlio")) "$file guards"
        Require-Panlio ($source.Contains('TARGETED_DEVICE_FAMILY=1') -and $source.Contains('verify_app.py')) "$file iOS verification"
        if ($file -like '*testflight*') {
            Require-Panlio ($source.Contains('$RUNNER_TEMP/archive.log') -and $source.Contains('cat "$1"') -and !$source.Contains('tail -40') -and $source.Contains('68157440')) 'archive diagnostics or size'
        } else {
            foreach ($token in 'Panlio-iOS-Simulator-Screenshots','simctl io','simctl launch','09_share_card_1080x1350.png',':app:assembleDebug',':app:bundleRelease',':app:testDebugUnitTest',':app:lintDebug','assert actual == allowed','assert grants == allowed','META-INF/UPLOAD.RSA','swiftc -frontend -parse') {
                Require-Panlio ($source.Contains($token)) "missing CI step $token"
            }
        }
    }
    Write-Output "PASS - $($sources.Count) source/resource files checked. Native syntax, type checking and tests run in CI."
} finally { Pop-Location }
