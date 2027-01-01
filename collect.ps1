#Requires -Version 5.1
param(
    [int]$RetainDays = 14,
    [int]$TimeoutSec = 7
)

$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$baseDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$feedsPath = Join-Path $baseDir 'feeds.json'
$dataDir = Join-Path $baseDir 'data'
$jsonPath = Join-Path $dataDir 'exclusives.json'
$jsPath = Join-Path $dataDir 'exclusives.js'

if (-not (Test-Path $dataDir)) {
    New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
}

function Clean-Text([string]$s) {
    if ([string]::IsNullOrWhiteSpace($s)) { return '' }
    $t = [System.Net.WebUtility]::HtmlDecode($s)
    $t = [regex]::Replace($t, '<[^>]+>', ' ')
    $t = [regex]::Replace($t, '\s+', ' ').Trim()
    return $t
}

function Normalize-Title([string]$title) {
    $t = $title -replace '(\[단독\]|【단독】|<단독>|\(단독\)|\[특종\]|【특종】)', ''
    $t = $t -replace '[^가-힣a-zA-Z0-9]', ''
    return $t.ToLowerInvariant()
}

function Normalize-Url([string]$url) {
    if ([string]::IsNullOrWhiteSpace($url)) { return '' }
    try {
        $u = [Uri]$url
        $clean = ($u.Scheme + '://' + $u.Host + $u.AbsolutePath).TrimEnd('/')
        if ($u.Query -match 'idxno=\d+|articleId=\d+|id=\d+') {
            $clean += '?' + $Matches[0]
        }
        return $clean.ToLowerInvariant()
    } catch {
        return $url.Trim().ToLowerInvariant()
    }
}

function Parse-PubDate([string]$raw) {
    if ([string]::IsNullOrWhiteSpace($raw)) { return (Get-Date).ToString('o') }
    $s = $raw.Trim()
    $dt = [DateTimeOffset]::MinValue
    if ([DateTimeOffset]::TryParse($s, [ref]$dt)) {
        return $dt.ToLocalTime().ToString('yyyy-MM-ddTHH:mm:sszzz')
    }
    # Handle KST suffix
    $s2 = $s -replace '\bKST\b', '+0900' -replace '\bGMT\b', '+0000'
    if ([DateTimeOffset]::TryParse($s2, [ref]$dt)) {
        return $dt.ToLocalTime().ToString('yyyy-MM-ddTHH:mm:sszzz')
    }
    return (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
}

# Keyword dictionaries
$tier1Core = @(
    '미래에셋증권','한국투자증권','NH투자증권','삼성증권','KB증권','키움증권','메리츠증권','하나증권','신한투자증권',
    '대신증권','한화투자증권','유안타증권','교보증권','신영증권','유진투자증권','IBK투자증권','현대차증권','iM증권',
    'BNK투자증권','DB금융투자','LS증권','카카오페이증권','토스증권','증권사','증권업계','종투사','초대형IB','발행어음','IMA',
    '삼성자산운용','미래에셋자산운용','KB자산운용','한국투자신탁운용','신한자산운용','한화자산운용','키움투자자산운용',
    'NH-Amundi','NH아문디','타임폴리오','VIP자산운용','트러스톤','얼라인파트너스','자산운용','운용사','펀드','ETF','ETN','TDF',
    '사모펀드','PEF','사모투자','벤처캐피탈','리츠','REITs','퇴직연금','디폴트옵션','ISA'
)

$tier1Market = @(
    'IPO','기업공개','중복상장','상장폐지','상장','유상증자','무상증자','회사채','영구채','전환사채','CB','BW',
    'M&A','인수합병','우협','우선협상대상자','본입찰','경영권','지분','공개매수','블록딜','코스피','코스닥','공매도',
    '밸류업','주주환원','배당','자사주','ELS','DLS','랩어카운트','신탁','부동산PF','브릿지론','유동화','ABCP',
    '한국거래소','KRX','금융투자협회','금투협','예탁결제원','토큰증권','STO','스테이블코인','원화코인','가상자산','투자조합','회생'
)

$tier2Finance = @(
    'KB금융','신한금융','하나금융','우리금융','NH농협','농협금융','금융지주','국민은행','신한은행','하나은행','우리은행',
    '농협은행','기업은행','산업은행','수출입은행','카카오뱅크','케이뱅크','토스뱅크','인터넷은행','지방은행','시중은행','은행권','은행',
    '저축은행','상호금융','새마을금고','신협','삼성생명','한화생명','교보생명','삼성화재','DB손보','현대해상','메리츠화재','KB손보',
    '보험사','생보','손보','보험','신한카드','삼성카드','현대카드','KB국민카드','롯데카드','하나카드','우리카드','카드사','캐피탈','여전사',
    '금융위','금융위원회','금감원','금융감독원','한국은행','한은','기준금리','금통위','가계부채','DSR','주담대','성과급','희망퇴직','금융권','핀테크','네이버파이낸셜','카카오페이'
)

function Analyze-Article([string]$title, [string]$summary, [string]$section) {
    $text = "$title $summary"
    $matched1 = [System.Collections.Generic.List[string]]::new()
    $matched2 = [System.Collections.Generic.List[string]]::new()
    $score = 0

    foreach ($kw in $tier1Core) {
        if ($text.IndexOf($kw, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            if (-not $matched1.Contains($kw)) { $matched1.Add($kw) }
            $score += 22
        }
    }
    foreach ($kw in $tier1Market) {
        if ($kw -eq '지분' -and ($text -match '건물주|강제경매|경매|토지|아파트')) { continue }
        if ($text.IndexOf($kw, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            if (-not $matched1.Contains($kw)) { $matched1.Add($kw) }
            $score += 14
        }
    }
    foreach ($kw in $tier2Finance) {
        if ($text.IndexOf($kw, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            if (-not $matched2.Contains($kw)) { $matched2.Add($kw) }
            $score += 10
        }
    }

    if ($section -match '증권|마켓|금융') { $score += 8 }
    if ($score -gt 100) { $score = 100 }

    $tier = 3
    $tierLabel = '일반 경제·산업'
    if ($matched1.Count -gt 0) {
        $tier = 1
        $tierLabel = '증권·운용·자본시장'
    } elseif ($matched2.Count -gt 0) {
        $tier = 2
        $tierLabel = '은행·보험·카드·금융'
    }

    # Traditional economic daily follow-up angles & sources
    $angles = [System.Collections.Generic.List[string]]::new()
    $sources = [System.Collections.Generic.List[string]]::new()

    if ($text -match '스테이블코인|원화코인|토큰증권|STO|가상자산|코인|블록체인') {
        $angles.Add('금융지주·빅테크 합작(지분출자) 구도에서 계열 증권사·운용사의 수탁·발행·유통 역할 분담')
        $angles.Add('금융당국 가상자산 2단계 입법 및 자본시장법·외국환거래법 규제 정합성 검토')
        $sources.Add('금융위원회 금융혁신기획단·자본시장국')
        $sources.Add('참여 금융지주 디지털전략부 및 증권사 STO TF')
    }
    if ($text -match 'M&A|인수|매각|우협|우선협상|경영권|회생|투자조합|PEF|사모펀드') {
        $angles.Add('딜 밸류에이션·인수금융 구조(주관사·대주단) 및 매각 측/인수 측 시너지·재무 부담 점검')
        $angles.Add('기존 재무적투자자(FI)·투자조합의 회수(Exit) 수익률 및 잔여 지분 오버행 여부 확인')
        $sources.Add('매각·인수 자문 증권사 IB본부')
        $sources.Add('해당 기업 IR·기획실 및 주요 PEF/LP 관계자')
    }
    if ($text -match '중복상장|IPO|기업공개|상장|유상증자|공개매수|밸류업|자사주|배당') {
        $angles.Add('모회사·자회사 지분 희석 및 주주가치 영향, 한국거래소 상장예비심사 기준 충족 여부')
        $angles.Add('대표주관 증권사 공모 구조·수요예측 전망과 기관투자자(운용사·연기금) 반응 취재')
        $sources.Add('한국거래소 유가증권·코스닥시장본부')
        $sources.Add('대표주관 증권사 ECM본부 및 기관 운용역')
    }
    if ($text -match 'ETF|자산운용|운용사|펀드|퇴직연금|TDF|연금|ISA|수수료|보수') {
        $angles.Add('운용사 간 순자산(AUM) 점유율·총보수 경쟁 구도와 수익성(운용보수 마진) 영향 분석')
        $angles.Add('증권사 리테일·퇴직연금 채널 자금 유입 추이 및 후발 운용사 유사 상품 출시 움직임')
        $sources.Add('주요 자산운용사 ETF·마케팅 본부')
        $sources.Add('금융투자협회 및 대형 증권사 WM·연금부서')
    }
    if ($text -match '성과급|희망퇴직|인사|조직개편|연임|노조') {
        $angles.Add('실적(이자·수수료이익) 대비 인건비·판관비 비중(CIR) 및 증권·운용 등 비은행 계열사 성과급 비교')
        $angles.Add('인력 구조조정·성과보상 개편이 향후 영업력 및 인재 이탈(IB·운용 인력 이동)에 미치는 영향')
        $sources.Add('주요 금융지주·증권사 경영기획·HR팀')
        $sources.Add('증권사 노조 및 동종업계 IB·리서치 헤드헌팅 관계자')
    }
    if ($text -match '보험|생보|손보|카드|여전|캐피탈|결제|은행|대출|PF|채권|금리') {
        $angles.Add('자금조달 비용(여전채·회사채 금리) 및 지급여력(K-ICS)·자본비율·건전성 지표 변화 점검')
        $angles.Add('타 업권(증권사 브로커리지·신용공여·채권운용 등)으로의 자금 이동 및 수익성 파급효과')
        $sources.Add('신용평가사(한신평·나이스신평·한기평) 금융평가본부')
        $sources.Add('금융감독원 소관 감독국 및 업권 협회(생보·손보·여신·은행연합회)')
    }
    if ($text -match '한은|한국은행|세입|세제|예산|요금|물가|정부|국회|정책') {
        $angles.Add('거시경제·재정·통화정책 변화가 채권금리·외환시장·국내 증시 수급에 미치는 영향 분석')
        $angles.Add('증권사 리서치센터 매크로 애널리스트 시각 및 관련 수혜·피해 업종 밸류에이션 점검')
        $sources.Add('한국은행·기획재정부 출입처 및 국책연구원')
        $sources.Add('대형 증권사 리서치센터 매크로·채권 애널리스트')
    }
    if ($text -match '재건축|재초환|부담금|부동산|분양|주택') {
        $angles.Add('정비사업 지연·사업성 저하가 부동산PF 대주단(증권사·캐피탈·저축은행) 충당금 및 리파이낸싱에 미치는 영향')
        $angles.Add('건설사 신용등급·회사채 차환 여건과 증권사 부동산금융(IB) 딜 파이프라인 점검')
        $sources.Add('증권사 부동산금융(PF) 본부 및 신탁사')
        $sources.Add('신용평가사 건설·부동산PF 담당 애널리스트')
    }

    if ($angles.Count -eq 0) {
        $angles.Add('해당 이슈가 관련 상장사 실적·주가 및 업종 전반의 수익성·경쟁 구도에 미치는 파급효과 점검')
        $angles.Add('감독당국·주무부처 후속 제도 정비 가능성과 증권가(리서치·기관) 시각 확인')
        $sources.Add('해당 기업 IR·홍보팀 및 경쟁사 관계자')
        $sources.Add('증권사 담당 섹터 애널리스트 및 주무부처')
    }

    $tags = [System.Collections.Generic.List[string]]::new()
    foreach ($x in $matched1) { if ($tags.Count -lt 6) { $tags.Add($x) } }
    foreach ($x in $matched2) { if ($tags.Count -lt 6 -and -not $tags.Contains($x)) { $tags.Add($x) } }

    return @{
        tier = $tier
        tierLabel = $tierLabel
        score = $score
        tags = @($tags)
        angles = @($angles | Select-Object -First 2)
        sources = @($sources | Select-Object -First 2)
    }
}

function Fetch-FeedBytes([string]$url, [int]$timeoutSec) {
    $req = [System.Net.HttpWebRequest]::Create($url)
    $req.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36'
    $req.Timeout = $timeoutSec * 1000
    $req.ReadWriteTimeout = $timeoutSec * 1000
    $req.AllowAutoRedirect = $true
    $resp = $req.GetResponse()
    try {
        $stream = $resp.GetResponseStream()
        $ms = New-Object System.IO.MemoryStream
        $stream.CopyTo($ms)
        return @{
            bytes = $ms.ToArray()
            contentType = $resp.ContentType
        }
    } finally {
        $resp.Close()
    }
}

function Decode-FeedText($bytes, [string]$contentType) {
    $headAscii = [System.Text.Encoding]::ASCII.GetString($bytes, 0, [Math]::Min(300, $bytes.Length))
    if ($headAscii -match 'encoding\s*=\s*["''](euc-kr|ks_c_5601|cp949)["'']' -or $contentType -match 'euc-kr|cp949') {
        return [System.Text.Encoding]::GetEncoding(949).GetString($bytes)
    }
    return [System.Text.Encoding]::UTF8.GetString($bytes)
}

function Extract-Items([string]$xmlText) {
    $list = [System.Collections.Generic.List[hashtable]]::new()
    # Try XML first
    try {
        $cleanXml = $xmlText -replace '[\x00-\x08\x0B\x0C\x0E-\x1F]', ''
        [xml]$doc = $cleanXml
        $nodes = $doc.SelectNodes('//item')
        if ($nodes -and $nodes.Count -gt 0) {
            foreach ($n in $nodes) {
                $t = ''
                if ($n.title -is [string]) { $t = $n.title } elseif ($n.title.'#cdata-section') { $t = $n.title.'#cdata-section' } elseif ($n.title.InnerText) { $t = $n.title.InnerText }
                $l = ''
                if ($n.link -is [string]) { $l = $n.link } elseif ($n.link.InnerText) { $l = $n.link.InnerText }
                $d = ''
                if ($n.description -is [string]) { $d = $n.description } elseif ($n.description.'#cdata-section') { $d = $n.description.'#cdata-section' } elseif ($n.description.InnerText) { $d = $n.description.InnerText }
                $p = ''
                if ($n.pubDate -is [string]) { $p = $n.pubDate } elseif ($n.pubDate.InnerText) { $p = $n.pubDate.InnerText }
                if (-not $p -and $n.'date') { $p = $n.'date' }
                $list.Add(@{ title = $t; link = $l; description = $d; pubDate = $p })
            }
            return $list
        }
    } catch {
        # Fallback regex below
    }

    $itemMatches = [regex]::Matches($xmlText, '<item[\s>][\s\S]*?</item>', 'IgnoreCase')
    foreach ($m in $itemMatches) {
        $blk = $m.Value
        $t = if ($blk -match '<title[^>]*>(?:<!\[CDATA\[)?([\s\S]*?)(?:\]\]>)?</title>') { $Matches[1] } else { '' }
        $l = if ($blk -match '<link[^>]*>(?:<!\[CDATA\[)?([\s\S]*?)(?:\]\]>)?</link>') { $Matches[1] } else { '' }
        $d = if ($blk -match '<description[^>]*>(?:<!\[CDATA\[)?([\s\S]*?)(?:\]\]>)?</description>') { $Matches[1] } else { '' }
        $p = if ($blk -match '<pubDate[^>]*>(?:<!\[CDATA\[)?([\s\S]*?)(?:\]\]>)?</pubDate>') { $Matches[1] } else { '' }
        $list.Add(@{ title = $t; link = $l; description = $d; pubDate = $p })
    }
    return $list
}

# Load existing archive
$byKey = @{}
$byTitle = @{}
if (Test-Path $jsonPath) {
    try {
        $existing = Get-Content -Path $jsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $cutoff = (Get-Date).AddDays(-$RetainDays)
        foreach ($art in $existing.articles) {
            $dt = [DateTimeOffset]::MinValue
            if ([DateTimeOffset]::TryParse($art.pubDate, [ref]$dt)) {
                if ($dt.LocalDateTime -lt $cutoff) { continue }
            }
            # Re-run analyzer so updated logic applies cleanly
            $analysis = Analyze-Article $art.title $art.summary $art.section
            $obj = [ordered]@{
                id = $art.id
                title = $art.title
                link = $art.link
                media = $art.media
                section = $art.section
                group = $art.group
                pubDate = $art.pubDate
                collectedAt = $art.collectedAt
                summary = $art.summary
                tier = $analysis.tier
                tierLabel = $analysis.tierLabel
                score = $analysis.score
                tags = $analysis.tags
                angles = $analysis.angles
                sources = $analysis.sources
            }
            $uKey = Normalize-Url $art.link
            $tKey = Normalize-Title $art.title
            if ($uKey) { $byKey[$uKey] = $obj }
            if ($tKey) { $byTitle[$tKey] = $uKey }
        }
    } catch {}
}

$feeds = Get-Content -Path $feedsPath -Raw -Encoding UTF8 | ConvertFrom-Json
$feedStats = [System.Collections.Generic.List[object]]::new()
$totalFetchedItems = 0
$newCount = 0
$okFeeds = 0
$failFeeds = 0
$nowIso = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
$exclPattern = '(\[단독\]|【단독】|<단독>|\(단독\)|\[특종\]|【특종】)'

Write-Host "[단독 데스크] $($feeds.Count)개 RSS 피드 수집 시작..." -ForegroundColor Cyan

foreach ($f in $feeds) {
    $status = 'ok'
    $errMsg = ''
    $itemCount = 0
    $exclCount = 0
    try {
        $res = Fetch-FeedBytes -url $f.url -timeoutSec $TimeoutSec
        $xmlText = Decode-FeedText -bytes $res.bytes -contentType $res.contentType
        $items = Extract-Items -xmlText $xmlText
        $itemCount = $items.Count
        $totalFetchedItems += $itemCount
        $okFeeds++

        foreach ($it in $items) {
            $title = Clean-Text $it.title
            if ($title -notmatch $exclPattern) { continue }
            $exclCount++

            $link = Clean-Text $it.link
            $summary = Clean-Text $it.description
            if ($summary.Length -gt 240) { $summary = $summary.Substring(0, 237) + '...' }
            $pubIso = Parse-PubDate $it.pubDate

            $uKey = Normalize-Url $link
            $tKey = Normalize-Title $title
            if ([string]::IsNullOrWhiteSpace($uKey) -or [string]::IsNullOrWhiteSpace($tKey)) { continue }

            if ($byKey.ContainsKey($uKey)) {
                # Update summary if previously empty
                if ([string]::IsNullOrWhiteSpace($byKey[$uKey].summary) -and -not [string]::IsNullOrWhiteSpace($summary)) {
                    $byKey[$uKey].summary = $summary
                }
                continue
            }
            if ($byTitle.ContainsKey($tKey)) {
                $existingKey = $byTitle[$tKey]
                if ($byKey.ContainsKey($existingKey) -and [string]::IsNullOrWhiteSpace($byKey[$existingKey].summary) -and -not [string]::IsNullOrWhiteSpace($summary)) {
                    $byKey[$existingKey].summary = $summary
                }
                continue
            }

            $analysis = Analyze-Article $title $summary $f.section
            $idHash = [BitConverter]::ToString(([System.Security.Cryptography.MD5]::Create()).ComputeHash([System.Text.Encoding]::UTF8.GetBytes($uKey))).Replace('-','').Substring(0,12).ToLowerInvariant()

            $articleObj = [ordered]@{
                id = $idHash
                title = $title
                link = $link
                media = $f.media
                section = $f.section
                group = $f.group
                pubDate = $pubIso
                collectedAt = $nowIso
                summary = $summary
                tier = $analysis.tier
                tierLabel = $analysis.tierLabel
                score = $analysis.score
                tags = $analysis.tags
                angles = $analysis.angles
                sources = $analysis.sources
            }
            $byKey[$uKey] = $articleObj
            $byTitle[$tKey] = $uKey
            $newCount++
        }
    } catch {
        $status = 'fail'
        $failFeeds++
        $errMsg = $_.Exception.Message.Split([char]10)[0]
    }

    $feedStats.Add([ordered]@{
        media = $f.media
        section = $f.section
        group = $f.group
        url = $f.url
        status = $status
        items = $itemCount
        exclusives = $exclCount
        error = $errMsg
    })
}

# Sort articles: Tier ASC, then pubDate DESC
$sortedArticles = @($byKey.Values | Sort-Object -Property @{Expression={ $_.tier }; Ascending=$true}, @{Expression={ $_.pubDate }; Descending=$true})

$t1Count = @($sortedArticles | Where-Object { $_.tier -eq 1 }).Count
$t2Count = @($sortedArticles | Where-Object { $_.tier -eq 2 }).Count
$t3Count = @($sortedArticles | Where-Object { $_.tier -eq 3 }).Count

$payload = [ordered]@{
    updatedAt = $nowIso
    retainDays = $RetainDays
    stats = [ordered]@{
        totalFeeds = $feeds.Count
        okFeeds = $okFeeds
        failFeeds = $failFeeds
        scannedItems = $totalFetchedItems
        totalExclusives = $sortedArticles.Count
        newExclusives = $newCount
        tier1 = $t1Count
        tier2 = $t2Count
        tier3 = $t3Count
    }
    feeds = @($feedStats)
    articles = $sortedArticles
}

$jsonText = $payload | ConvertTo-Json -Depth 6
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($jsonPath, $jsonText, $utf8NoBom)
[System.IO.File]::WriteAllText($jsPath, "window.__DANDOK_DATA__ = " + $jsonText + ";`n", $utf8NoBom)

Write-Host "[완료] 피드 $okFeeds/$($feeds.Count) 성공 | 스캔 ${totalFetchedItems}건 | 누적 단독 $($sortedArticles.Count)건 (신규 +${newCount}건)" -ForegroundColor Green
Write-Host "       증권·운용(Tier1): ${t1Count}건 | 은행·보험·카드(Tier2): ${t2Count}건 | 일반경제(Tier3): ${t3Count}건" -ForegroundColor Yellow
