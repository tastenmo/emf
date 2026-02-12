# Configuration
$pdf24Path = "C:\Program Files\PDF24\pdf24-DocTool.exe"
$inputFolder = ".\"
$outputFolder = ".\pdf"

# Ensure output directory exists
if (!(Test-Path $outputFolder)) {
    New-Item -ItemType Directory -Path $outputFolder | Out-Null
}

# Get all EMF files
$files = Get-ChildItem -Path $inputFolder -Filter *.emf

Write-Host "Starting batch conversion to A4 Landscape..." -ForegroundColor Yellow

foreach ($file in $files) {
    $outputFile = Join-Path $outputFolder ($file.BaseName + ".pdf")
    
    Write-Host "Processing: $($file.Name)" -ForegroundColor Cyan
    
    # PDF24 DocTool with profile - syntax: -convertToPDF -profile <profileId> file -outputFile output
    & $pdf24Path -convertToPDF -profile "user/WinCCReport" $file.FullName -outputFile $outputFile
    
    if (Test-Path $outputFile) {
        Write-Host "  Created: $($file.BaseName).pdf" -ForegroundColor Green
    } else {
        Write-Host "  Failed to create PDF" -ForegroundColor Red
    }
}

Write-Host "Success! All files converted to A4 Landscape." -ForegroundColor Green