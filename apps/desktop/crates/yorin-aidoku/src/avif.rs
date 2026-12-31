//! AVIF page images, which `image` only reads with the system's dav1d: the container with `avif-parse`, the AV1
//! frames with `re_rav1d` (dav1d in Rust, built without assembly, so it needs no nasm either). Only needed when a
//! source measures or draws a page; an untouched page reaches the webview as its original bytes.

use image::{Rgba, RgbaImage};
use re_rav1d::dav1d::{pixel, Decoder, Picture, PixelLayout, PlanarImageComponent, Settings};

/// The largest page decoded, as for a canvas.
const MAX_PIXELS: u32 = 64_000_000;

pub fn is_avif(data: &[u8]) -> bool {
    data.get(4..12) == Some(b"ftypavif")
}

pub fn decode(mut data: &[u8]) -> Option<RgbaImage> {
    let avif = avif_parse::read_avif(&mut data).ok()?;
    let color = frame(avif.primary_item.to_vec())?;
    let alpha = match &avif.alpha_item {
        Some(item) => Some(frame(item.to_vec())?),
        None => None,
    };
    let (width, height) = (color.width(), color.height());
    if alpha
        .as_ref()
        .is_some_and(|a| (a.width(), a.height()) != (width, height))
    {
        return None;
    }
    let colors = Samples::new(&color)?;
    let alphas = match &alpha {
        Some(picture) => Some(Samples::new(picture)?),
        None => None,
    };
    let layout = color.pixel_layout();
    let (step_x, step_y) = match layout {
        PixelLayout::I420 => (2, 2),
        PixelLayout::I422 => (2, 1),
        PixelLayout::I400 | PixelLayout::I444 => (1, 1),
    };
    let matrix = color.matrix_coefficients();
    let (kr, kb) = match matrix {
        pixel::MatrixCoefficients::BT709 => (0.2126, 0.0722),
        pixel::MatrixCoefficients::BT2020NonConstantLuminance | pixel::MatrixCoefficients::BT2020ConstantLuminance => {
            (0.2627, 0.0593)
        }
        _ => (0.299, 0.114),
    };
    let kg = 1.0 - kr - kb;
    let byte = |v: f32| (v * 255.0).round().clamp(0.0, 255.0) as u8;

    Some(RgbaImage::from_fn(width, height, |x, y| {
        let (cx, cy) = (x / step_x, y / step_y);
        let [r, g, b] = if layout == PixelLayout::I400 {
            [colors.luma(x, y); 3]
        } else if matrix == pixel::MatrixCoefficients::Identity {
            // The planes are G, B, R.
            [
                colors.luma_of(PlanarImageComponent::V, cx, cy),
                colors.luma(x, y),
                colors.luma_of(PlanarImageComponent::U, cx, cy),
            ]
        } else {
            let luma = colors.luma(x, y);
            let cb = colors.chroma(PlanarImageComponent::U, cx, cy);
            let cr = colors.chroma(PlanarImageComponent::V, cx, cy);
            let r = luma + 2.0 * (1.0 - kr) * cr;
            let b = luma + 2.0 * (1.0 - kb) * cb;
            [r, (luma - kr * r - kb * b) / kg, b]
        };
        let a = alphas.as_ref().map_or(1.0, |s| s.luma(x, y).clamp(0.0, 1.0));
        let k = if avif.premultiplied_alpha && a > 0.0 {
            1.0 / a
        } else {
            1.0
        };
        Rgba([byte(r * k), byte(g * k), byte(b * k), byte(a)])
    }))
}

/// The one frame of a still image's AV1 data.
fn frame(data: Vec<u8>) -> Option<Picture> {
    let mut settings = Settings::new();
    settings.set_n_threads(1);
    settings.set_max_frame_delay(1);
    settings.set_frame_size_limit(MAX_PIXELS);
    let mut decoder = Decoder::with_settings(&settings).ok()?;
    let mut pending = match decoder.send_data(data, None, None, None) {
        Ok(()) => false,
        Err(e) if e.is_again() => true,
        Err(_) => return None,
    };
    // A few rounds: the decoder may want the rest of the data before it has the frame.
    for _ in 0..16 {
        match decoder.get_picture() {
            Ok(picture) => return Some(picture),
            Err(e) if e.is_again() && pending => match decoder.send_pending_data() {
                Ok(()) => pending = false,
                Err(e) if e.is_again() => {}
                Err(_) => return None,
            },
            Err(_) => return None,
        }
    }
    None
}

/// A frame's planes read as fractions: luma 0 to 1, chroma around 0.
struct Samples {
    planes: Vec<(re_rav1d::dav1d::Plane, usize)>,
    wide: bool,
    luma_zero: f32,
    luma_span: f32,
    chroma_zero: f32,
    chroma_span: f32,
}

impl Samples {
    fn new(picture: &Picture) -> Option<Self> {
        let bits = picture.bits_per_component()?.0;
        let scale = f32::from(1u16 << (bits - 8));
        let max = f32::from((1u16 << bits) - 1);
        let full = picture.color_range() == pixel::YUVRange::Full;
        let components: &[PlanarImageComponent] = if picture.pixel_layout() == PixelLayout::I400 {
            &[PlanarImageComponent::Y]
        } else {
            &[
                PlanarImageComponent::Y,
                PlanarImageComponent::U,
                PlanarImageComponent::V,
            ]
        };
        Some(Self {
            planes: components
                .iter()
                .map(|&c| (picture.plane(c), picture.stride(c) as usize))
                .collect(),
            wide: picture.bit_depth() > 8,
            luma_zero: if full { 0.0 } else { 16.0 * scale },
            luma_span: if full { max } else { 219.0 * scale },
            chroma_zero: 128.0 * scale,
            chroma_span: if full { max } else { 224.0 * scale },
        })
    }

    fn raw(&self, component: PlanarImageComponent, x: u32, y: u32) -> f32 {
        let (plane, stride) = &self.planes[usize::from(component)];
        let row = y as usize * stride;
        if self.wide {
            let i = row + x as usize * 2;
            f32::from(u16::from_ne_bytes([plane[i], plane[i + 1]]))
        } else {
            f32::from(plane[row + x as usize])
        }
    }

    fn luma_of(&self, component: PlanarImageComponent, x: u32, y: u32) -> f32 {
        (self.raw(component, x, y) - self.luma_zero) / self.luma_span
    }

    fn luma(&self, x: u32, y: u32) -> f32 {
        self.luma_of(PlanarImageComponent::Y, x, y)
    }

    fn chroma(&self, component: PlanarImageComponent, x: u32, y: u32) -> f32 {
        (self.raw(component, x, y) - self.chroma_zero) / self.chroma_span
    }
}
