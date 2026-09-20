<#
  Eyes Up - Copyright (c) 2026 KTM (abitofmoss). All Rights Reserved.
  No redistribution or reuse of this code or assets without permission. See LICENSE.

  make-bar-icons.ps1 - draw the marks the minimap button bar's toggle can wear.

      pwsh tools\make-bar-icons.ps1             # previews only
      pwsh tools\make-bar-icons.ps1 -Ship       # ...and write textures\bar-*.tga

  WHY OUR OWN ART RATHER THAN BLIZZARD'S. The obvious way to offer "a map pin
  look" is to reach for an atlas name and hope. The corner map already tried that
  once -- two atlas names and an old file, all three of which came up empty on
  live, and the corner sat unframed until it got its own RING.tga (see the long
  note in Corner.lua). A shipped TGA is a thing a patch cannot rename out from
  under us, and the bar's icon is the one part of it the player is looking at.

  THE EYE IS NOT DRAWN HERE. That choice keeps using textures\logo-icon.tga, the
  addon's own mark, which make-icon.ps1 draws and the AddOns list also shows.
  Drawing a second copy of it would be two files to keep in step for no gain.

  Same rules as make-icon.ps1, and for the same reasons: one flat gold mark on an
  opaque dark ground, no gradients and no interior detail, drawn at 4x and scaled
  down so edges average coverage instead of being anti-aliased against the
  background. 64px rather than 128 -- this one is drawn at 20-40px on screen and
  never larger, so the extra mip is weight with nothing on it.

  Output is uncompressed 32-bit TGA. WoW loads no other kind reliably, and it
  reports neither failure -- the texture just draws blank.
#>
param(
	[int] $Size = 64,
	[switch] $Ship,
	[string] $PreviewDir
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$repo = Split-Path -Parent $PSScriptRoot
if (-not $PreviewDir) { $PreviewDir = Join-Path $repo 'source-art' }
if (-not (Test-Path $PreviewDir)) { New-Item -ItemType Directory -Path $PreviewDir -Force | Out-Null }

if ($Size -band ($Size - 1)) { throw "Size must be a power of two, got $Size" }
$SS = 4                                  # supersample factor
$N = $Size * $SS

# The same gold and the same ground as the addon's own thumbnail, so a player who
# swaps the mark gets a different shape and not a different palette.
$GOLD = [System.Drawing.Color]::FromArgb(255, 252, 191, 74)
$GROUND = [System.Drawing.Color]::FromArgb(255, 12, 12, 14)

function New-Pen {
	param([double] $Width)
	$pen = New-Object System.Drawing.Pen($GOLD, [float]$Width)
	$pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
	$pen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
	$pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
	return $pen
}

function Fill-Dot {
	param($g, [double] $cx, [double] $cy, [double] $r)
	$brush = New-Object System.Drawing.SolidBrush($GOLD)
	try { $g.FillEllipse($brush, [float]($cx - $r), [float]($cy - $r), [float](2 * $r), [float](2 * $r)) }
	finally { $brush.Dispose() }
}

$draw = @{
	# A map pin: the round head, the taper down to a point, and the hole. Drawn as
	# an outline rather than a solid teardrop -- a solid one is a gold blob at the
	# size this is actually seen at, and the hole is what makes it read as a pin
	# rather than a balloon.
	pin  = {
		param($g)
		$cx = 0.5 * $N
		$hy = 0.40 * $N        # centre of the head
		$hr = 0.245 * $N       # its radius
		$ty = 0.90 * $N        # the point

		$pen = New-Pen (0.085 * $N)
		try {
			# The head, left open at the bottom where the shoulders meet it.
			# GDI+ angles run CLOCKWISE FROM EAST with y pointing down, so 145 deg
			# is the lower left and a 250 deg sweep comes back round to the lower
			# right -- everything but the gap the shoulders fill. Get this wrong by
			# taking the angles as counter-clockwise and the arc opens at the TOP,
			# leaving the shoulders hanging off a pin with no head.
			$g.DrawArc($pen, [float]($cx - $hr), [float]($hy - $hr),
				[float](2 * $hr), [float](2 * $hr), 145, 250)
			# The shoulders, starting exactly where the arc stopped.
			$sx = $hr * [Math]::Cos(35 * [Math]::PI / 180)
			$sy = $hr * [Math]::Sin(35 * [Math]::PI / 180)
			$g.DrawLine($pen, [float]($cx - $sx), [float]($hy + $sy), [float]$cx, [float]$ty)
			$g.DrawLine($pen, [float]($cx + $sx), [float]($hy + $sy), [float]$cx, [float]$ty)
		} finally { $pen.Dispose() }

		Fill-Dot $g $cx $hy (0.085 * $N)
	}

	# What the addon actually puts on screen: the ring, and one blip in it. The
	# same mark make-icon.ps1 offers as a thumbnail candidate, for anyone who
	# would rather the bar wore the map than the eye.
	ring = {
		param($g)
		$r = 0.355 * $N
		$pen = New-Pen (0.095 * $N)
		try { $g.DrawEllipse($pen, [float](0.5 * $N - $r), [float](0.5 * $N - $r), [float](2 * $r), [float](2 * $r)) }
		finally { $pen.Dispose() }

		$a = -[Math]::PI / 4
		$d = 0.155 * $N
		$bx = 0.5 * $N + $d * [Math]::Cos($a)
		$by = 0.5 * $N + $d * [Math]::Sin($a)
		Fill-Dot $g $bx $by (0.115 * $N)
	}

	# Three dots in a row. Nothing to do with gathering, and that is the point:
	# it is the mark every interface uses for "there is more folded up behind
	# this", which is exactly what the toggle does.
	dots = {
		param($g)
		$r = 0.095 * $N
		foreach ($x in 0.235, 0.5, 0.765) { Fill-Dot $g ($x * $N) (0.5 * $N) $r }
	}
}

function Write-TGA {
	param([System.Drawing.Bitmap] $Bitmap, [string] $Path)
	$rect = New-Object System.Drawing.Rectangle(0, 0, $Size, $Size)
	$data = $Bitmap.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly,
		[System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
	$bytes = New-Object byte[] ($data.Stride * $Size)
	[System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
	$Bitmap.UnlockBits($data)

	$fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Create)
	try {
		# datatypecode 2 = uncompressed true-colour; descriptor 0x08 = 8 alpha bits
		# with a bottom-left origin, so rows go out bottom-up.
		$hdr = [byte[]](0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0,
			($Size -band 0xFF), (($Size -shr 8) -band 0xFF),
			($Size -band 0xFF), (($Size -shr 8) -band 0xFF), 32, 8)
		$fs.Write($hdr, 0, $hdr.Length)
		for ($y = $Size - 1; $y -ge 0; $y--) { $fs.Write($bytes, $y * $data.Stride, $Size * 4) }
	} finally { $fs.Dispose() }
}

foreach ($name in ($draw.Keys | Sort-Object)) {
	$big = New-Object System.Drawing.Bitmap($N, $N, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
	$g = [System.Drawing.Graphics]::FromImage($big)
	try {
		$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::None
		$g.Clear($GROUND)
		& $draw[$name] $g
	} finally { $g.Dispose() }

	$small = New-Object System.Drawing.Bitmap($Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
	$gs = [System.Drawing.Graphics]::FromImage($small)
	try {
		$gs.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
		$gs.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
		$gs.Clear($GROUND)
		$gs.DrawImage($big, 0, 0, $Size, $Size)
	} finally { $gs.Dispose(); $big.Dispose() }

	$png = Join-Path $PreviewDir "bar-$name.png"
	$small.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
	"preview  $png"

	if ($Ship) {
		$dir = Join-Path $repo 'textures'
		if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
		$tga = Join-Path $dir "bar-$name.tga"
		Write-TGA -Bitmap $small -Path $tga
		"SHIPPED  $tga  ${Size}x${Size} uncompressed 32-bit"
	}

	$small.Dispose()
}

if (-not $Ship) { "`nNothing shipped. Re-run with -Ship to write textures\bar-*.tga" }
