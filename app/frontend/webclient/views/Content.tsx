import { defineComponent, ref, onMounted, onBeforeUnmount, inject } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useHead } from 'unhead';
import RequireSignupModal from '../components/modals/require-signup.modal.vue';
import SubscriptionPaywallModal from '../components/modals/subscription-paywall.modal.vue';
import Content from '../app/models/Content';
import CButton from '../components/forms/c-button';
import CSpinner from '../components/c-spinner';

const IconInline = ({ icon, size = 14 }: { icon: string; size?: number }) => {
    const normalized = icon
        .replace(/([a-z])([A-Z])/g, '$1-$2')
        .replace(/([a-zA-Z])(\d)/g, '$1-$2')
        .toLowerCase();
    return (
        <svg class="icon" width={size} height={size} style={{ display: 'inline-block', verticalAlign: 'middle', marginRight: '4px' }}>
            <use xlinkHref={`#${normalized}`} />
        </svg>
    );
};
import EpisodesList from "@/components/content/EpisodesList";
import ResponsiveImage from '../components/ResponsiveImage';
import PluginOutlet from '../components/PluginOutlet';
import ContentRatingBadge from '../components/ContentRatingBadge';

export default defineComponent({
    name: 'ContentView',
    setup() {
        const currentUser = inject('currentUser');
        const $route = useRoute();
        const router = useRouter();
        const loading = ref(true);
        const contentData = ref<Content | null>(null);
        const showTrailer = ref(false);
        const activeSeason = ref<string | null>(null);
        const requireSignupModalRef = ref<any>(null);
        const subscriptionPaywallModalRef = ref<any>(null);
        const relatedContentScroll = ref<HTMLElement | null>(null);

        const onScroll = () => {
            document.body.classList.toggle('scrolled', window.scrollY > 120);
        };

        const getContent = async () => {
            try {
                const data = await Content.getById($route.params.id.toString());
                contentData.value = data;
                const seasons = ((data as any)?.seasons ?? []) as any[];
                if ((data as any)?.isTVShow && seasons.length > 0) {
                    activeSeason.value = String(seasons[0].id);
                }
                loading.value = false;
                if ((data as any)?.trailerUrl) {
                    await preloadTrailer((data as any).trailerUrl);
                    showTrailer.value = true;
                }
            } catch (error: any) {
                if (error.response?.status === 404) {
                    router.replace({ name: 'application.not-found' });
                }
            }
        };

        const openRequireSignupModal = () => {
            requireSignupModalRef.value?.setIsOpen(true);
        };

        const playContent = async () => {
            if (!currentUser) {
                openRequireSignupModal();
                return;
            }

            if (contentData.value?.premium && !(currentUser as any).is_subscribed) {
                subscriptionPaywallModalRef.value?.setIsOpen(true);
                return;
            }

            if (contentData.value?.isMovie) {
                router.push({ path: `/watch/${contentData.value.id}` }).catch(console.error);
            } else if (contentData.value?.continueWatching) {
                router.push({ path: `/watch/${contentData.value.id}/${contentData.value.continueWatching.episodeId}` }).catch(console.error);
            } else if (contentData.value?.seasons?.[0]?.episodes?.[0]) {
                router.push({ path: `/watch/${contentData.value.id}/${contentData.value.seasons[0].episodes[0].id}` }).catch(console.error);
            }
        };

        const playEpisode = (episodeId: string) => {
            if (!currentUser) {
                openRequireSignupModal();
                return;
            }

            if (!contentData.value?.available) {
                toast.error(t("content.not_available"));
                return;
            }

            // Find episode to check premium status
            const episode = contentData.value?.seasons?.flatMap(s => s.episodes).find(e => e.id === episodeId);
            if (episode?.premium && !(currentUser as any).is_subscribed) {
                subscriptionPaywallModalRef.value?.setIsOpen(true);
                return;
            }

            router.push(`/watch/${contentData.value?.id}/${episodeId}`);
        };

        const preloadTrailer = async (trailerSrc: string) => {
            if (trailerSrc.match(/\.m3u8/i)) return;
            const video = document.createElement('video');
            video.src = trailerSrc;
            video.load();
        };

        onMounted(async () => {
            await getContent();
            document.body.classList.add('content-route');
            window.addEventListener('scroll', onScroll);
            onScroll();

            const bannerWrapper = document.querySelector('.banner-wrapper') as HTMLElement;
            if (bannerWrapper && contentData.value) {
                const bannerUrl = contentData.value.images?.backdrop?.large?.webp
                    || contentData.value.images?.backdrop?.medium?.webp
                    || contentData.value.banner
                    || contentData.value.images?.poster?.large?.webp
                    || contentData.value.cover
                    || '';
                const image = new window.Image();
                image.src = bannerUrl;
                image.addEventListener('load', () => {
                    bannerWrapper.style.backgroundImage = `url(${image.src})`;
                    bannerWrapper.classList.add('banner-loaded');
                });
                image.addEventListener('error', () => {
                    bannerWrapper.style.backgroundImage = contentData.value?.cover
                        ? `url(${contentData.value.cover})`
                        : 'url(/assets/images/content_no_media.png)';
                    bannerWrapper.classList.add('banner-loaded');
                });
            }

            if (contentData.value) {
                useHead({
                    title: contentData.value.title,
                    meta: [{ name: 'description', content: contentData.value.description }]
                });
            }
        });

        onBeforeUnmount(() => {
            document.body.classList.remove('content-route');
            document.body.classList.remove('scrolled');
            window.removeEventListener('scroll', onScroll);
        });

        return () => (
            <div class="content-view">
                {loading.value ? (
                    <div class="content-view__loader">
                        <CSpinner />
                    </div>
                ) : (
                    (() => {
                        const content = contentData.value as any;
                        const seasons = (content?.seasons ?? []) as any[];
                        const relatedContent = (content?.relatedContent ?? []) as any[];

                        return (
                            <div
                                class="content-overview"
                                data-content-id={content?.id}
                                data-content-type={content?.isMovie ? 'movie' : 'tvshow'}
                            >
                                {/* Banner full-bleed */}
                                <div class="banner-wrapper">
                                    <div class="banner-wrapper__side-fade" />
                                    <div class="banner-wrapper__bottom-fade" />
                                </div>

                                {/* Detalles superpuestos */}
                                <div class="content-details">
                                    {(() => {
                                        const metaItems: any[] = [];

                                        if (content?.contentBadge) {
                                            const b = content.contentBadge;
                                            metaItems.push(
                                                <span
                                                    class="content-meta__text"
                                                    style={b.color ? { color: b.color } : undefined}
                                                >
                                                    {b.icon && <IconInline icon={b.icon} size={14} />}
                                                    {b.label}
                                                </span>
                                            );
                                        } else if (content?.isNew) {
                                            metaItems.push(
                                                <span class="content-meta__badge content-meta__badge--new">Nuevo</span>
                                            );
                                        }

                                        if (content?.year) {
                                            metaItems.push(
                                                <span class="content-meta__text">{content.year}</span>
                                            );
                                        }

                                        if (content?.content_rating) {
                                            metaItems.push(
                                                <span class="content-meta__badge content-meta__badge--rating"
                                                      style={{ borderColor: content.content_rating.color || '#fff' }}>
                                                    {content.content_rating.name}
                                                </span>
                                            );
                                        }

                                        if (content?.rating) {
                                            metaItems.push(
                                                <span class="content-meta__rating">
                                                    <span class="content-meta__star">★</span>
                                                    {content.rating}
                                                </span>
                                            );
                                        }

                                        if (content?.isTVShow && seasons.length > 0) {
                                            metaItems.push(
                                                <span class="content-meta__text">
                                                    {seasons.length} temporada{seasons.length !== 1 ? 's' : ''}
                                                </span>
                                            );
                                        }

                                        return (
                                            <div class="content-meta">
                                                {metaItems.map((item, index) => (
                                                    <span class="content-meta__entry" key={`meta-${index}`}>
                                                        {index > 0 && <span class="content-meta__dot" />}
                                                        {item}
                                                    </span>
                                                ))}
                                            </div>
                                        );
                                    })()}

                                    {/* Título / Logo */}
                                    {content?.images?.logo && (content.images.logo.original || content.images.logo.medium || content.images.logo.small) ? (
                                        <div class="content-logo">
                                            <ResponsiveImage images={content.images.logo} type="logo" alt={content?.title || ''} />
                                        </div>
                                    ) : (
                                        <h1 class="content-title">{content?.title}</h1>
                                    )}

                                    {/* Descripción */}
                                    <p class="content-description">{content?.description}</p>

                                    {/* Content Descriptors */}
                                    {content?.content_descriptors && content.content_descriptors.length > 0 && (
                                        <div class="content-descriptors">
                                            {content.content_descriptors.map((d: any) => (
                                                <span key={d.key} class="content-descriptor-chip">
                                                    {d.name}
                                                </span>
                                            ))}
                                        </div>
                                    )}

                                    {/* Acciones — se mantienen CButton con su icon prop */}
                                    <div class="content-actions">
                                        {contentData.value?.available ? (
                                            <>
                                                <CButton
                                                    icon={contentData.value?.premium && !(currentUser as any)?.is_subscribed ? 'lock' : 'play-circle'}
                                                    class={['content-actions__btn--primary', (contentData.value?.premium && !(currentUser as any)?.is_subscribed) ? 'premium-btn' : '']}
                                                    onClick={playContent}
                                                >
                                                    {content?.continueWatching?.finished ? 'Ver de nuevo' : content?.continueWatching ? 'Continuar viendo' : 'Reproducir'}
                                                </CButton>

                                                <PluginOutlet
                                                    name="content:actions"
                                                    context={{ content: contentData.value, currentUser }}
                                                />
                                            </>
                                        ) : (
                                            <p class="content-actions__unavailable">
                                                Este contenido no está disponible en este momento.
                                            </p>
                                        )}
                                    </div>

                                    <PluginOutlet
                                        name="content:below-actions"
                                        context={{ content: contentData.value, currentUser }}
                                    />

                                    {/* Episodios */}
                                    {content?.isTVShow && (
                                        seasons.length > 0 ? (
                                            <div class="content-episodes">
                                                <EpisodesList
                                                    seasons={seasons}
                                                    activeSeason={activeSeason.value || ''}
                                                    disabled={!contentData.value?.available}
                                                    onUpdate:activeSeason={val => activeSeason.value = val}
                                                    onPlayEpisode={playEpisode}
                                                />
                                            </div>
                                        ) : (
                                            <p class="content-episodes__empty">
                                                No hay temporadas disponibles para este programa.
                                            </p>
                                        )
                                    )}

                                    {/* Cast / Characters */}
                                    {content?.castMembers?.length > 0 && (
                                        <section class="content-cast">
                                            <h3 class="content-cast__title">Cast</h3>
                                            <div class="content-cast__scroll">
                                                {content.castMembers.map((cm: any) => (
                                                    <div key={cm.id} class="content-cast__card">
                                                        <div class="content-cast__card-img-wrapper">
                                                            {cm.avatar_url || cm.profile_path ? (
                                                                <img
                                                                    src={cm.avatar_url || `https://image.tmdb.org/t/p/w185${cm.profile_path}`}
                                                                    alt={cm.name}
                                                                    class="content-cast__card-img"
                                                                    loading="lazy"
                                                                />
                                                            ) : (
                                                                <div class="content-cast__card-placeholder">
                                                                    <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                                                                        <path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"/>
                                                                        <circle cx="12" cy="7" r="4"/>
                                                                    </svg>
                                                                </div>
                                                            )}
                                                        </div>
                                                        <p class="content-cast__card-name">{cm.name}</p>
                                                        <p class="content-cast__card-character">as {cm.character_name}</p>
                                                    </div>
                                                ))}
                                            </div>
                                        </section>
                                    )}

                                    {/* Contenido relacionado */}
                                    {relatedContent.length > 0 && (
                                        <section class="content-related">
                                            <div class="content-related__head">
                                                <h3 class="content-related__title">Quizás te guste</h3>
                                                <p class="content-related__subtitle">Más historias con una vibra parecida.</p>
                                            </div>

                                            <div ref={relatedContentScroll} class="content-related__scroll">
                                                {relatedContent.map((relatedItem: any) => (
                                                    <router-link
                                                        key={relatedItem.id}
                                                        to={{ name: 'content.show', params: { id: relatedItem.id }, force: true }}
                                                        class="content-related__card"
                                                    >
                                                        <ResponsiveImage
                                                            images={relatedItem.images}
                                                            type="backdrop"
                                                            fallback={relatedItem.banner || relatedItem.cover}
                                                            alt={relatedItem.title}
                                                            class="content-related__card-img"
                                                        />
                                                        <div class="content-related__card-glow" />
                                                        <div class="content-related__card-overlay">
                                                            <div class="content-related__card-meta">
                                                                {relatedItem.year && (
                                                                    <span class="content-related__card-year">{relatedItem.year}</span>
                                                                )}
                                                                <span class="content-related__card-type">
                                                                    {relatedItem.isMovie ? 'Pelicula' : 'Serie'}
                                                                </span>
                                                            </div>
                                                            <span class="content-related__card-title">{relatedItem.title}</span>
                                                        </div>
                                                    </router-link>
                                                ))}
                                            </div>
                                        </section>
                                    )}

                                    <PluginOutlet
                                        name="content:below-related"
                                        context={{ content: contentData.value, currentUser }}
                                    />
                                </div>

                                <RequireSignupModal
                                    ref={requireSignupModalRef}
                                    content-name={content?.title}
                                    onOpenSignupModal={() => { }}
                                />

                                <SubscriptionPaywallModal
                                    ref={subscriptionPaywallModalRef}
                                />
                            </div>
                        );
                    })()
                )}
            </div>
        );
    }
});