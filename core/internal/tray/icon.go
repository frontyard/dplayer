package tray

// Rasterizes the app icon (assets/co.frontyard.player.svg — rounded-rect
// gradient, stroke ring, play triangle) into raw pixel data at startup, so
// the tray can ship IconPixmap / icon-data even when the icon theme has no
// installed co.frontyard.player to resolve. Rendered at 4x and box-
// downsampled for antialiasing; pure Go, no assets needed.

import (
	"bytes"
	"image"
	"image/png"
	"math"
	"sync"
)

// sniPixmap marshals to the SNI a(iiay) signature: one entry per size,
// Data is ARGB32 in network byte order (premultiplied, like
// QImage::Format_ARGB32).
type sniPixmap struct {
	W    int32
	H    int32
	Data []byte
}

var (
	iconOnce    sync.Once
	iconPixmaps []sniPixmap
	iconPNG     []byte
)

func buildIcons() {
	for _, sz := range []int{22, 24, 32, 48, 64} {
		img := renderIcon(sz)
		iconPixmaps = append(iconPixmaps, sniPixmap{
			W: int32(sz), H: int32(sz), Data: argbBytes(img),
		})
		if sz == 64 {
			var buf bytes.Buffer
			if err := png.Encode(&buf, img); err == nil {
				iconPNG = buf.Bytes()
			}
		}
	}
}

func trayPixmaps() []sniPixmap {
	iconOnce.Do(buildIcons)
	return iconPixmaps
}

// trayIconPNG is the 64px PNG used as the menu item's icon-data.
func trayIconPNG() []byte {
	iconOnce.Do(buildIcons)
	return iconPNG
}

// --- menu icons -------------------------------------------------------------
// Freedesktop icon-names resolve through the host's theme; icon-data PNGs
// are the fallback for hosts without them. Menu glyphs are drawn on a
// 24x24 grid in a neutral mid-tone that reads on light and dark menus.

var menuCol = rgb{0.63, 0.63, 0.66} // ~#A0A0A8

func inRect(px, py, x, y, w, h float64) bool {
	return px >= x && px <= x+w && py >= y && py <= y+h
}

// segDist is the distance from (px,py) to the segment (x1,y1)-(x2,y2).
func segDist(px, py, x1, y1, x2, y2 float64) float64 {
	dx, dy := x2-x1, y2-y1
	l2 := dx*dx + dy*dy
	if l2 == 0 {
		return dist(px, py, x1, y1)
	}
	t := ((px-x1)*dx + (py-y1)*dy) / l2
	if t < 0 {
		t = 0
	} else if t > 1 {
		t = 1
	}
	return dist(px, py, x1+t*dx, y1+t*dy)
}

// glyph paints one menu icon (play|pause|prev|next|quit) at (px,py) in a
// 24-unit grid; returns false when the pixel is outside the glyph.
func glyph(kind string, px, py float64) bool {
	const w = 2.4 // stroke width
	switch kind {
	case "play":
		return inTri(px, py, 8, 5, 8, 19, 19, 12)
	case "pause":
		return inRect(px, py, 7, 5, 3.6, 14) || inRect(px, py, 13.4, 5, 3.6, 14)
	case "prev":
		return inRect(px, py, 5.5, 5, 2.6, 14) || inTri(px, py, 18.5, 5, 18.5, 19, 8.8, 12)
	case "next":
		return inRect(px, py, 15.9, 5, 2.6, 14) || inTri(px, py, 5.5, 5, 5.5, 19, 15.2, 12)
	case "quit":
		return segDist(px, py, 7, 7, 17, 17) <= w/2 || segDist(px, py, 17, 7, 7, 17) <= w/2
	}
	return false
}

// menuIconPNG renders a 24px PNG for a dbusmenu icon-data property.
func menuIconPNG(kind string) []byte {
	size := 24
	w := size * ss
	scale := float64(w) / 24.0
	hi := image.NewNRGBA(image.Rect(0, 0, w, w))
	for y := 0; y < w; y++ {
		for x := 0; x < w; x++ {
			px := (float64(x) + 0.5) / scale
			py := (float64(y) + 0.5) / scale
			if glyph(kind, px, py) {
				i := hi.PixOffset(x, y)
				hi.Pix[i+0] = uint8(menuCol[0]*255 + 0.5)
				hi.Pix[i+1] = uint8(menuCol[1]*255 + 0.5)
				hi.Pix[i+2] = uint8(menuCol[2]*255 + 0.5)
				hi.Pix[i+3] = 255
			}
		}
	}
	var buf bytes.Buffer
	if err := png.Encode(&buf, downsample(hi, size)); err != nil {
		return nil
	}
	return buf.Bytes()
}

// argbBytes converts straight-alpha NRGBA to premultiplied ARGB (A,R,G,B
// byte order) as the SNI spec expects.
func argbBytes(img *image.NRGBA) []byte {
	w, h := img.Bounds().Dx(), img.Bounds().Dy()
	out := make([]byte, 0, w*h*4)
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			i := img.PixOffset(x, y)
			r, g, b, a := img.Pix[i], img.Pix[i+1], img.Pix[i+2], img.Pix[i+3]
			out = append(out, a,
				uint8(uint16(r)*uint16(a)/255),
				uint8(uint16(g)*uint16(a)/255),
				uint8(uint16(b)*uint16(a)/255))
		}
	}
	return out
}

// --- rasterizer: mirrors co.frontyard.player.svg (viewBox 128x128) -----------

const ss = 4 // supersample factor

var (
	gradBg0 = hexCol(0x4F, 0x37, 0x8B)
	gradBg1 = hexCol(0x38, 0x1E, 0x72)
	gradFg0 = hexCol(0xEA, 0xDD, 0xFF)
	gradFg1 = hexCol(0xD0, 0xBC, 0xFF)
	ringCol = hexCol(0xD0, 0xBC, 0xFF)
)

type rgb [3]float64 // linear 0..1 (kept in sRGB space; good enough for icons)

func hexCol(r, g, b uint8) rgb { return rgb{float64(r) / 255, float64(g) / 255, float64(b) / 255} }

func lerp(a, b, t float64) float64 { return a + (b-a)*t }

func grad(c0, c1 rgb, t float64) rgb {
	if t < 0 {
		t = 0
	} else if t > 1 {
		t = 1
	}
	return rgb{lerp(c0[0], c1[0], t), lerp(c0[1], c1[1], t), lerp(c0[2], c1[2], t)}
}

func inRoundRect(px, py, x, y, w, h, r float64) bool {
	if px < x || px > x+w || py < y || py > y+h {
		return false
	}
	cx := px
	if cx < x+r {
		cx = x + r
	} else if cx > x+w-r {
		cx = x + w - r
	}
	cy := py
	if cy < y+r {
		cy = y + r
	} else if cy > y+h-r {
		cy = y + h - r
	}
	dx, dy := px-cx, py-cy
	return dx*dx+dy*dy <= r*r
}

func inTri(px, py, x1, y1, x2, y2, x3, y3 float64) bool {
	d := (px-x3)*(y2-y3) - (x2-x3)*(py-y3)
	if d == 0 {
		return false
	}
	a := ((px-x3)*(y3-y1) + (x1-x3)*(py-y3)) / d
	b := ((px-x1)*(y1-y2) + (x2-x1)*(py-y1)) / d
	c := 1 - a - b
	return a >= 0 && b >= 0 && c >= 0
}

// renderIcon draws bg-rect → ring → triangle into an NRGBA at `size` px.
func renderIcon(size int) *image.NRGBA {
	w := size * ss
	scale := float64(w) / 128.0
	hi := image.NewNRGBA(image.Rect(0, 0, w, w))
	for y := 0; y < w; y++ {
		for x := 0; x < w; x++ {
			px := (float64(x) + 0.5) / scale
			py := (float64(y) + 0.5) / scale

			var r, g, b, a float64
			// rect(8,8,112,112,rx=26), objectBoundingBox diagonal gradient
			if inRoundRect(px, py, 8, 8, 112, 112, 26) {
				t := ((px-8)/112 + (py-8)/112) / 2
				c := grad(gradBg0, gradBg1, t)
				r, g, b, a = c[0], c[1], c[2], 1
			}
			// circle(64,64,r=34,w=5) → ring 31.5..36.5 at 55% alpha
			if d := dist(px, py, 64, 64); d >= 31.5 && d <= 36.5 {
				r, g, b, a = over(r, g, b, a, ringCol[0], ringCol[1], ringCol[2], 0.55)
			}
			// triangle M56 46 L88 64 L56 82 Z, diagonal gradient over bbox
			if inTri(px, py, 56, 46, 88, 64, 56, 82) {
				t := ((px-56)/32 + (py-46)/36) / 2
				c := grad(gradFg0, gradFg1, t)
				r, g, b, a = over(r, g, b, a, c[0], c[1], c[2], 1)
			}
			i := hi.PixOffset(x, y)
			hi.Pix[i+0] = uint8(r*255 + 0.5)
			hi.Pix[i+1] = uint8(g*255 + 0.5)
			hi.Pix[i+2] = uint8(b*255 + 0.5)
			hi.Pix[i+3] = uint8(a*255 + 0.5)
		}
	}
	return downsample(hi, size)
}

func dist(px, py, cx, cy float64) float64 {
	dx, dy := px-cx, py-cy
	return math.Sqrt(dx*dx + dy*dy)
}

// over composites a source color at alpha sa over dest (straight alpha).
func over(dr, dg, db, da, sr, sg, sb, sa float64) (float64, float64, float64, float64) {
	oa := sa + da*(1-sa)
	if oa == 0 {
		return 0, 0, 0, 0
	}
	return (sr*sa + dr*da*(1-sa)) / oa,
		(sg*sa + dg*da*(1-sa)) / oa,
		(sb*sa + db*da*(1-sa)) / oa,
		oa
}

// downsample box-averages ss×ss blocks from the hi-res image.
func downsample(hi *image.NRGBA, size int) *image.NRGBA {
	out := image.NewNRGBA(image.Rect(0, 0, size, size))
	inv := 1.0 / float64(ss*ss)
	for y := 0; y < size; y++ {
		for x := 0; x < size; x++ {
			var r, g, b, a uint32
			for sy := 0; sy < ss; sy++ {
				for sx := 0; sx < ss; sx++ {
					i := hi.PixOffset(x*ss+sx, y*ss+sy)
					r += uint32(hi.Pix[i])
					g += uint32(hi.Pix[i+1])
					b += uint32(hi.Pix[i+2])
					a += uint32(hi.Pix[i+3])
				}
			}
			i := out.PixOffset(x, y)
			out.Pix[i+0] = uint8(float64(r) * inv)
			out.Pix[i+1] = uint8(float64(g) * inv)
			out.Pix[i+2] = uint8(float64(b) * inv)
			out.Pix[i+3] = uint8(float64(a) * inv)
		}
	}
	return out
}
