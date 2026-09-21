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

  WHITE MARKS ON A TRANSPARENT GROUND, and that is what makes the two colour
  pickers on the settings page possible. The mark and the tile behind it are drawn
  as separate textures in game -- a solid fill underneath, the mark over it with
  SetVertexColor. Bake a gold mark onto a dark tile, as the addon thumbnail does,
  and the two can never be told apart again: tinting that texture multiplies the
  gold, so picking blue gives you a dark blue-brown rather than blue. White art
  multiplies to exactly the colour chosen.

  THE EYE IS DRAWN HERE TOO, for the same reason -- textures\logo-icon.tga is the
  addon's own thumbnail and is opaque gold on black, which cannot be recoloured.
  That file stays where it is and keeps its job in the AddOns list; the bar wears
  texturesar-eye.tga, the same shape, drawn to be tinted.

  ALPHA COMES FROM COVERAGE, NOT FROM GDI+. Drawing white straight onto a
  transparent bitmap and scaling that down interpolates each pixel's colour
  towards transparent BLACK, which leaves a dark fringe around every edge. So the
  mark is drawn white on black, opaque, and scaled down as an ordinary greyscale
  image -- then each pixel's brightness becomes the alpha and the colour becomes
  flat white. Same anti-aliasing, no fringe, and the result tints cleanly.

  Otherwise the rules are make-icon.ps1's, for its reasons: one flat mark, no
  gradients and no interior detail, drawn at 4x and scaled down so edges average
  coverage. 64px rather than 128 -- this is drawn at 20-40px on screen and never
  larger, so the extra mip is weight with nothing on it.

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

# Drawn white on black. Neither is the colour anything ends up: white is what
# tints cleanly, and black is only the backdrop the coverage is measured against
# before it becomes alpha. The gold the bar wears by default lives in
# Constants.lua as iconBarIconColor, which is the same 252/191/74.
$GOLD = [System.Drawing.Color]::White
$GROUND = [System.Drawing.Color]::Black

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
	# The addon's own mark, the same shape make-icon.ps1 draws for the AddOns list
	# -- kept in step by hand, which is cheap for two Beziers and a dot, and much
	# cheaper than teaching one script to write two kinds of file.
	eye  = {
		param($g)
		$cy = 0.5 * $N
		$x0 = 0.07 * $N; $x1 = 0.93 * $N
		$c0 = 0.30 * $N; $c1 = 0.70 * $N
		$path = New-Object System.Drawing.Drawing2D.GraphicsPath
		$path.AddBezier($x0, $cy, $c0, 0.05 * $N, $c1, 0.05 * $N, $x1, $cy)
		$path.AddBezier($x1, $cy, $c1, 0.95 * $N, $c0, 0.95 * $N, $x0, $cy)
		$pen = New-Pen (0.085 * $N)
		try { $g.DrawPath($pen, $path) } finally { $pen.Dispose(); $path.Dispose() }

		Fill-Dot $g (0.5 * $N) $cy (0.145 * $N)
	}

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

	# Brightness becomes alpha, colour becomes flat white. See the header: doing
	# this here rather than drawing onto transparency is what keeps the edges clean.
	$rect = New-Object System.Drawing.Rectangle(0, 0, $Size, $Size)
	$bits = $small.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite,
		[System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
	$px = New-Object byte[] ($bits.Stride * $Size)
	[System.Runtime.InteropServices.Marshal]::Copy($bits.Scan0, $px, 0, $px.Length)
	for ($i = 0; $i -lt $px.Length; $i += 4) {
		# BGRA in memory. The three channels are equal here, so any one of them is
		# the coverage; take green and stop pretending it matters which.
		$px[$i + 3] = $px[$i + 1]
		$px[$i] = 255; $px[$i + 1] = 255; $px[$i + 2] = 255
	}
	[System.Runtime.InteropServices.Marshal]::Copy($px, 0, $bits.Scan0, $px.Length)
	$small.UnlockBits($bits)

	# THE PREVIEW IS COMPOSITED, THE TGA IS NOT. White on transparent is the right
	# thing to ship and the wrong thing to look at -- it opens as an empty square
	# in anything with a pale background. So the preview shows what the bar will
	# actually draw: the mark in its default gold over its default tile.
	$png = Join-Path $PreviewDir "bar-$name.png"
	$shot = New-Object System.Drawing.Bitmap($Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
	$gp = [System.Drawing.Graphics]::FromImage($shot)
	try {
		$gp.Clear([System.Drawing.Color]::FromArgb(255, 12, 12, 14))    # iconBarIconBg
		$tint = New-Object System.Drawing.Imaging.ColorMatrix
		$tint.Matrix00 = 252 / 255; $tint.Matrix11 = 191 / 255; $tint.Matrix22 = 74 / 255
		$attr = New-Object System.Drawing.Imaging.ImageAttributes
		$attr.SetColorMatrix($tint)
		$box = New-Object System.Drawing.Rectangle(0, 0, $Size, $Size)
		$gp.DrawImage($small, $box, 0, 0, $Size, $Size,
			[System.Drawing.GraphicsUnit]::Pixel, $attr)
		$attr.Dispose()
	} finally { $gp.Dispose() }
	$shot.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
	$shot.Dispose()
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
