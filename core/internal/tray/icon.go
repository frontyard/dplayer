package tray

// Renders assets/systray.svg into SNI pixmaps. The light-colored variant is
// the SVG color; the dark variant is used when the desktop is light.

import (
	"image"
	"image/color"
	"math"
	"sync"

	"github.com/frontyard/dplayer/core/internal/ipc"
	"golang.org/x/image/vector"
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
	iconOnce       sync.Once
	lightPixmapSet []sniPixmap
	darkPixmapSet  []sniPixmap
	lightIconColor = color.NRGBA{R: 0xee, G: 0xee, B: 0xee, A: 0xff}
	darkIconColor  = color.NRGBA{R: 0x33, G: 0x33, B: 0x33, A: 0xff}
)

func buildIcons(fg color.NRGBA) []sniPixmap {
	pixmaps := make([]sniPixmap, 0, 6)
	for _, sz := range []int{16, 22, 24, 32, 48, 64} {
		img := renderIcon(sz, fg)
		pixmaps = append(pixmaps, sniPixmap{
			W: int32(sz), H: int32(sz), Data: argbBytes(img),
		})
	}
	return pixmaps
}

func pixmapSets() (light, dark []sniPixmap) {
	iconOnce.Do(func() {
		lightPixmapSet = buildIcons(lightIconColor)
		darkPixmapSet = buildIcons(darkIconColor)
	})
	return lightPixmapSet, darkPixmapSet
}

func iconForAppearance(appearance ipc.Appearance) ([]sniPixmap, string) {
	light, dark := pixmapSets()
	if useLightIcon(appearance) {
		return clonePixmaps(light), "systray"
	}
	return clonePixmaps(dark), ""
}

func clonePixmaps(in []sniPixmap) []sniPixmap {
	out := make([]sniPixmap, len(in))
	for i, pm := range in {
		out[i] = pm
		out[i].Data = append([]byte(nil), pm.Data...)
	}
	return out
}

// GNOME reports its light style as no-preference, so only explicit dark keeps
// the light artwork. Without portal data keep the dark-panel fallback.
func useLightIcon(appearance ipc.Appearance) bool {
	if !appearance.Available {
		return true
	}
	return appearance.ColorScheme == ipc.ColorSchemeDark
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

func renderIcon(size int, fg color.NRGBA) *image.NRGBA {
	img := image.NewNRGBA(image.Rect(0, 0, size, size))
	scale := float32(size) / 16

	drawIconPath(img, fg, func(z *vector.Rasterizer) {
		addProgressRing(z, float64(scale))
	})
	drawIconPath(img, fg, func(z *vector.Rasterizer) {
		addCircle(z, 2.34*scale, 10.64*scale, 1.4*scale)
	})
	drawPlay(img, scale, fg)
	return img
}

func drawIconPath(img *image.NRGBA, fg color.NRGBA, add func(*vector.Rasterizer)) {
	z := vector.NewRasterizer(img.Bounds().Dx(), img.Bounds().Dy())
	add(z)
	z.Draw(img, img.Bounds(), image.NewUniform(fg), image.Point{})
}

func addProgressRing(z *vector.Rasterizer, scale float64) {
	outerStart := math.Atan2(1-8, 8-8)
	outerEnd := math.Atan2(10.958-8, 1.656-8)
	innerEnd := math.Atan2(10.324-8, 3.016-8)
	innerStart := math.Atan2(2.5-8, 8-8)

	z.MoveTo(float32(8*scale), float32(1*scale))
	arcTo(z, 8, 8, 7, outerStart, positiveDelta(outerStart, outerEnd), scale)
	z.LineTo(float32(3.016*scale), float32(10.324*scale))
	arcTo(z, 8, 8, 5.5, innerEnd, negativeDelta(innerEnd, innerStart), scale)
	z.ClosePath()
}

func positiveDelta(start, end float64) float64 {
	delta := math.Mod(end-start, 2*math.Pi)
	if delta < 0 {
		delta += 2 * math.Pi
	}
	return delta
}

func negativeDelta(start, end float64) float64 {
	delta := math.Mod(end-start, 2*math.Pi)
	if delta > 0 {
		delta -= 2 * math.Pi
	}
	return delta
}

func arcTo(z *vector.Rasterizer, cx, cy, r, start, delta, scale float64) {
	steps := int(math.Ceil(math.Abs(delta) / (math.Pi / 180)))
	for i := 1; i <= steps; i++ {
		angle := start + delta*float64(i)/float64(steps)
		z.LineTo(
			float32((cx+r*math.Cos(angle))*scale),
			float32((cy+r*math.Sin(angle))*scale),
		)
	}
}

func addCircle(z *vector.Rasterizer, cx, cy, r float32) {
	const kappa = 0.5522847498309136
	z.MoveTo(cx+r, cy)
	z.CubeTo(cx+r, cy+kappa*r, cx+kappa*r, cy+r, cx, cy+r)
	z.CubeTo(cx-kappa*r, cy+r, cx-r, cy+kappa*r, cx-r, cy)
	z.CubeTo(cx-r, cy-kappa*r, cx-kappa*r, cy-r, cx, cy-r)
	z.CubeTo(cx+kappa*r, cy-r, cx+r, cy-kappa*r, cx+r, cy)
	z.ClosePath()
}

type iconPoint struct {
	x, y float32
}

func drawPlay(img *image.NRGBA, scale float32, fg color.NRGBA) {
	points := [3]iconPoint{{6.4, 5.6}, {10.4, 8}, {6.4, 10.4}}

	drawIconPath(img, fg, func(z *vector.Rasterizer) {
		z.MoveTo(points[0].x*scale, points[0].y*scale)
		z.LineTo(points[1].x*scale, points[1].y*scale)
		z.LineTo(points[2].x*scale, points[2].y*scale)
		z.ClosePath()
	})
	for i, p0 := range points {
		p1 := points[(i+1)%len(points)]
		drawIconPath(img, fg, func(z *vector.Rasterizer) {
			addStrokeSegment(z,
				p0.x*scale, p0.y*scale,
				p1.x*scale, p1.y*scale,
				scale,
			)
		})
		drawIconPath(img, fg, func(z *vector.Rasterizer) {
			addCircle(z, p0.x*scale, p0.y*scale, 0.5*scale)
		})
	}
}

func addStrokeSegment(z *vector.Rasterizer, x1, y1, x2, y2, width float32) {
	dx, dy := x2-x1, y2-y1
	length := float32(math.Hypot(float64(dx), float64(dy)))
	nx := -dy / length * width / 2
	ny := dx / length * width / 2
	z.MoveTo(x1+nx, y1+ny)
	z.LineTo(x2+nx, y2+ny)
	z.LineTo(x2-nx, y2-ny)
	z.LineTo(x1-nx, y1-ny)
	z.ClosePath()
}
