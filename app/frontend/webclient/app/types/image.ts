export interface ImageVariantSet {
  avif?: string;
  webp: string;
}

export interface ImageVariants {
  original: ImageVariantSet;
  thumbnail?: ImageVariantSet;
  small?: ImageVariantSet;
  medium?: ImageVariantSet;
  large?: ImageVariantSet;
  xlarge?: ImageVariantSet;
}

export interface ImageData {
  variants: ImageVariants;
}

export interface ContentImages {
  poster?: ImageVariants;
  backdrop?: ImageVariants;
  /** Backdrop resolved for the current user's locale (falls back to neutral). */
  localized_backdrop?: ImageVariants;
  logo?: ImageVariants;
}

export interface EpisodeImages {
  episode_thumbnail?: ImageVariants;
}
