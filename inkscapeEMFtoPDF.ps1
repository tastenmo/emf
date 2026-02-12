# Configuration
$inkscapePath = "C:\Program Files\Inkscape\bin\inkscape.com"
$inputFolder = (Resolve-Path ".\").Path
$outputFolder = Join-Path $inputFolder "pdf"

# Optional: apply actions (not required for this flow)
$useActions = $false
$exportActions = "page-fit-to-selection"

# A4 landscape target size at 96 DPI
$a4WidthMm = 297
$a4HeightMm = 210
$marginLeftMm = 0
$marginTopMm = 0
$marginRightMm = 10
$marginBottomMm = 10
$pxPerMm = 96 / 25.4
$a4WidthPx = [math]::Round($a4WidthMm * $pxPerMm)
$a4HeightPx = [math]::Round($a4HeightMm * $pxPerMm)
$marginLeftPx = [math]::Round($marginLeftMm * $pxPerMm)
$marginTopPx = [math]::Round($marginTopMm * $pxPerMm)
$marginRightPx = [math]::Round($marginRightMm * $pxPerMm)
$marginBottomPx = [math]::Round($marginBottomMm * $pxPerMm)
$innerWidthPx = $a4WidthPx - ($marginLeftPx + $marginRightPx)
$innerHeightPx = $a4HeightPx - ($marginTopPx + $marginBottomPx)

if ($innerWidthPx -le 0 -or $innerHeightPx -le 0) {
	Write-Host "Margin too large for A4 page size." -ForegroundColor Red
	exit 1
}

function Format-InkscapeNumber {
	param([double]$value)
	return $value.ToString("0.###", [System.Globalization.CultureInfo]::InvariantCulture)
}

if (!(Test-Path $inkscapePath)) {
	Write-Host "Inkscape not found at: $inkscapePath" -ForegroundColor Red
	Write-Host "Update `$inkscapePath to match your installation." -ForegroundColor Yellow
	exit 1
}

$useHiddenWindow = $true
$allowVisibleFallback = $true

function Invoke-Inkscape {
	param(
		[string[]]$arguments,
		[string]$expectedOutputPath
	)

	$exitCode = 0
	$stderrPath = Join-Path $outputFolder "inkscape_stderr.txt"
	$stdoutPath = Join-Path $outputFolder "inkscape_stdout.txt"

	if ($useHiddenWindow) {
		$proc = Start-Process -FilePath $inkscapePath `
			-ArgumentList $arguments `
			-WindowStyle Hidden `
			-RedirectStandardError $stderrPath `
			-RedirectStandardOutput $stdoutPath `
			-PassThru -Wait
		$exitCode = $proc.ExitCode
	} else {
		& $inkscapePath @arguments
		$exitCode = $LASTEXITCODE
	}

	$hasOutput = $true
	if ($expectedOutputPath) {
		$hasOutput = Test-Path $expectedOutputPath
	}

	if (($exitCode -ne 0 -or -not $hasOutput) -and $allowVisibleFallback -and $useHiddenWindow) {
		Write-Host "  Hidden run failed; retrying visible..." -ForegroundColor Yellow
		& $inkscapePath @arguments
		$exitCode = $LASTEXITCODE
	}

	return $exitCode
}

# Ensure output directory exists
if (!(Test-Path $outputFolder)) {
	New-Item -ItemType Directory -Path $outputFolder | Out-Null
}

# Get all EMF files
$files = Get-ChildItem -Path $inputFolder -Filter *.emf

Write-Host "Starting batch conversion with Inkscape..." -ForegroundColor Yellow

foreach ($file in $files) {
	$outputFile = Join-Path $outputFolder ($file.BaseName + ".pdf")

	Write-Host "Processing: $($file.Name)" -ForegroundColor Cyan

	# Step 1: export to a temporary SVG
	$tempSvg = Join-Path $outputFolder ($file.BaseName + "_tmp.svg")

	Invoke-Inkscape @(
		"$($file.FullName)",
		'--batch-process',
		'--export-type=svg',
		'--export-area-drawing',
		'-o',
		"$tempSvg"
	) $tempSvg

	$retry = 0
	while (!(Test-Path $tempSvg) -and $retry -lt 5) {
		Start-Sleep -Milliseconds 200
		$retry++
	}

	if (!(Test-Path $tempSvg)) {
		Write-Host "  Failed to create temporary SVG" -ForegroundColor Red
		continue
	}

	# Step 2: query drawing bounds from the SVG
	$query = & $inkscapePath '--query-x' '--query-y' '--query-width' '--query-height' $tempSvg

	if ($query.Count -lt 4) {
		Write-Host "  Failed to query drawing size" -ForegroundColor Red
		Remove-Item $tempSvg -ErrorAction SilentlyContinue
		continue
	}

	$x = [double]$query[0]
	$y = [double]$query[1]
	$w = [double]$query[2]
	$h = [double]$query[3]

	if ($w -le 0 -or $h -le 0) {
		Write-Host "  Invalid drawing size" -ForegroundColor Red
		Remove-Item $tempSvg -ErrorAction SilentlyContinue
		continue
	}

	# Step 3: set A4 page size and viewBox to include margins
	# Keep existing left/top spacing from the EMF; only add right/bottom margins by default.
	$viewX = $x - $marginLeftPx
	$viewY = $y - $marginTopPx
	$viewW = $w + $marginLeftPx + $marginRightPx
	$viewH = $h + $marginTopPx + $marginBottomPx

	[xml]$svgDoc = Get-Content -Path $tempSvg -Raw
	$svgRoot = $svgDoc.DocumentElement
	$svgRoot.SetAttribute('width', "${a4WidthMm}mm")
	$svgRoot.SetAttribute('height', "${a4HeightMm}mm")
	$svgRoot.SetAttribute('viewBox', "$(Format-InkscapeNumber $viewX) $(Format-InkscapeNumber $viewY) $(Format-InkscapeNumber $viewW) $(Format-InkscapeNumber $viewH)")
	$svgDoc.Save($tempSvg)

	# Step 4: export A4 PDF from the adjusted SVG
	if ($useActions) {
		Invoke-Inkscape @(
			"$tempSvg",
			'--batch-process',
			'--export-type=pdf',
			'--export-area-page',
			"--actions=$exportActions",
			'-o',
			"$outputFile"
		) $outputFile
	} else {
		Invoke-Inkscape @(
			"$tempSvg",
			'--batch-process',
			'--export-type=pdf',
			'--export-area-page',
			'-o',
			"$outputFile"
		) $outputFile
	}

	Remove-Item $tempSvg -ErrorAction SilentlyContinue

	if (Test-Path $outputFile) {
		Write-Host "  Created: $($file.BaseName).pdf" -ForegroundColor Green
	} else {
		Write-Host "  Failed to create PDF" -ForegroundColor Red
	}
}

Write-Host "Done. All files processed." -ForegroundColor Green
