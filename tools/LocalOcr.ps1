# Windows PowerShell 5.1, local emulator testing only
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Media.Ocr.OcrEngine,Windows.Foundation,ContentType=WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder,Windows.Foundation,ContentType=WindowsRuntime]
$null = [Windows.Globalization.Language,Windows.Foundation,ContentType=WindowsRuntime]
$engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage([Windows.Globalization.Language]::new('zh-Hans-CN'))
if (!$engine) { throw 'Install Windows Chinese OCR first.' }
$asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and $_.GetGenericArguments().Count -eq 1 } | Select-Object -First 1
function Wait-OcrOperation($op,[Type]$type) {
  $task = $asTask.MakeGenericMethod($type).Invoke($null,@($op))
  $task.GetAwaiter().GetResult()
}
function Read-OcrImage([byte[]]$bytes) {
  $stream = [System.IO.MemoryStream]::new($bytes)
  $bitmap = $null
  try {
    $ras = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($stream)
    $decoder = Wait-OcrOperation ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($ras)) ([Windows.Graphics.Imaging.BitmapDecoder])
    if ($decoder.PixelWidth -gt 4096 -or $decoder.PixelHeight -gt 4096) { throw 'Image too large' }
    $bitmap = Wait-OcrOperation ($decoder.GetSoftwareBitmapAsync([Windows.Graphics.Imaging.BitmapPixelFormat]::Bgra8,[Windows.Graphics.Imaging.BitmapAlphaMode]::Ignore)) ([Windows.Graphics.Imaging.SoftwareBitmap])
    $result = Wait-OcrOperation ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])
    $rows = @(foreach ($line in $result.Lines) {
      if (!$line.Words.Count) { continue }
      $left=$decoder.PixelWidth; $top=$decoder.PixelHeight; $right=0; $bottom=0
      foreach ($word in $line.Words) {
        $r=$word.BoundingRect
        $left=[Math]::Min([double]$left,[double]$r.X)
        $top=[Math]::Min([double]$top,[double]$r.Y)
        $right=[Math]::Max([double]$right,[double]($r.X+$r.Width))
        $bottom=[Math]::Max([double]$bottom,[double]($r.Y+$r.Height))
      }
      [pscustomobject]@{
        value=($line.Text -replace '(?<=\p{IsCJKUnifiedIdeographs}) (?=\p{IsCJKUnifiedIdeographs})','')
        x=$left/$decoder.PixelWidth; y=$top/$decoder.PixelHeight
        w=($right-$left)/$decoder.PixelWidth; h=($bottom-$top)/$decoder.PixelHeight
      }
    })
    return (ConvertTo-Json -InputObject $rows -Compress)
  } finally {
    if ($bitmap) { $bitmap.Dispose() }
    $stream.Dispose()
  }
}
$server = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,18762)
$server.Start()
try {
  $hdc = 'D:\Software\devecoCode\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
  if (!(Test-Path $hdc)) { $hdc = 'hdc.exe' }
  if (!(& $hdc fport ls | Select-String 'tcp:18762 tcp:18762.*Reverse')) { & $hdc rport tcp:18762 tcp:18762 }
  Write-Host 'LingShi OCR ready. Ctrl+C to stop.'
  while ($true) {
    if (!$server.Pending()) { Start-Sleep -Milliseconds 100; continue }
    $client = $server.AcceptTcpClient()
    try {
      $client.ReceiveTimeout = 5000
      $client.SendTimeout = 5000
      $s = $client.GetStream()
      $header = ''
      while (!$header.EndsWith("`r`n`r`n")) {
        $b = $s.ReadByte()
        if ($b -lt 0 -or $header.Length -gt 8192) { throw 'Bad header' }
        $header += [char]$b
      }
      if (!$header.StartsWith('POST /ocr ') -or $header -notmatch '(?i)Content-Length: *(\d+)') { throw 'Bad request' }
      $length = [int]$Matches[1]
      if ($length -gt 8388608 -or $length -lt 1) { throw 'Bad length' }
      $bytes = New-Object byte[] $length
      for ($i=0; $i -lt $length; $i+=$read) {
        $read = $s.Read($bytes,$i,$length-$i)
        if ($read -le 0) { throw 'Incomplete' }
      }
      $body = [Text.Encoding]::UTF8.GetBytes([string](Read-OcrImage $bytes))
      $head = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: application/json; charset=utf-8`r`nContent-Length: $($body.Length)`r`nConnection: close`r`n`r`n")
      $s.Write($head,0,$head.Length)
      $s.Write($body,0,$body.Length)
    } catch { Write-Warning $_.Exception.Message } finally { $client.Close() }
  }
} finally { $server.Stop() }

