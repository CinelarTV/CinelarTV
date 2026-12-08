import { defineComponent, computed, inject, onMounted, ref, getCurrentInstance } from 'vue';
import { useRouter } from 'vue-router';
import { useHead } from 'unhead';
import { toast } from 'vue-sonner';
import { ajax } from '../lib/Ajax';
import CIcon from '../components/c-icon.vue';
import ContentRow from '../components/content-row.vue';
import HomeCarousel from '../components/HomeCarousel';
import PluginOutlet from '@/components/PluginOutlet';

export default defineComponent({
    name: 'CatalogByType',
    props: {
        endpoint: { type: String, required: true },
        title: { type: String, required: true },
        icon: { type: String, default: 'clapperboard' },
    },
    setup(props) {
        const router = useRouter();
        const currentUser = inject<any>('currentUser');
        const { $t } = getCurrentInstance()!.appContext.config.globalProperties;

        const catalog = ref<any>(null);
        const loading = ref(true);

        const bannerItems = computed(() => catalog.value?.banner_content || []);
        const sections = computed(() => catalog.value?.content || []);
        const shouldShowCarousel = computed(() => bannerItems.value.length > 0);

        useHead({ title: props.title });

        const loadCatalog = async () => {
            try {
                loading.value = true;
                const response = await ajax.get(props.endpoint);
                catalog.value = response.data;
            } catch (error) {
                console.error(`Error loading ${props.title}:`, error);
                toast.error(`No se pudo cargar ${props.title.toLowerCase()}`);
            } finally {
                loading.value = false;
            }
        };

        onMounted(loadCatalog);

        const findItem = (id: number | string) => {
            const inBanner = bannerItems.value.find((item: any) => item.id === id);
            if (inBanner) return inBanner;

            for (const section of sections.value) {
                const found = (section.content || []).find((item: any) => item.id === id);
                if (found) return found;
            }
            return null;
        };

        const showInfo = (id: number | string) => {
            router.push({ name: 'content.show', params: { id } });
        };

        const playContent = async (id: number | string) => {
            const item = findItem(id);
            await router.push(item?.watch_path || `/watch/${id}`);
        };

        const toggleCollection = async (id: number | string) => {
            if (!currentUser) {
                toast.error($t('js.user.login_required'));
                return;
            }
            try {
                await ajax.post('/users/collection/toggle.json', { content_id: id });
                toast.success($t('js.user.added_to_collection'));
            } catch (error) {
                console.error('Error updating collection:', error);
                toast.error($t('js.user.collection_error'));
            }
        };

        const toggleLike = async (id: number | string) => {
            if (!currentUser) {
                toast.error($t('js.user.login_required'));
                return;
            }
            const item = findItem(id);
            if (!item) return;

            try {
                await ajax.post(`/contents/${id}/like.json`);
                item.liked = !item.liked;
                item.disliked = false;
                toast.success(item.liked
                    ? $t('js.user.added_to_favorites', { title: item.title })
                    : $t('js.user.removed_from_favorites', { title: item.title }));
            } catch (error) {
                console.error('Error toggling like:', error);
                toast.error($t('js.user.like_error'));
            }
        };

        const toggleDislike = async (id: number | string) => {
            if (!currentUser) {
                toast.error($t('js.user.login_required'));
                return;
            }
            const item = findItem(id);
            if (!item) return;

            try {
                await ajax.post(`/contents/${id}/dislike.json`);
                item.disliked = !item.disliked;
                item.liked = false;
                toast.success(item.disliked
                    ? $t('js.user.added_to_dislikes', { title: item.title })
                    : $t('js.user.removed_from_dislikes', { title: item.title }));
            } catch (error) {
                console.error('Error toggling dislike:', error);
                toast.error($t('js.user.dislike_error'));
            }
        };

        return () => (
            <main class="min-h-screen pb-8">
                <PluginOutlet name="catalog:top" context={{ type: props.title }} />

                <header class="flex items-center gap-3 px-4 pb-4 pt-8 sm:px-6 md:px-8 lg:px-12">
                    <CIcon icon={props.icon} size={24} class="text-white/70" />
                    <h1 class="text-3xl font-semibold tracking-tight text-white sm:text-4xl">{props.title}</h1>
                </header>

                {loading.value ? (
                    <div class="flex min-h-[35vh] items-center justify-center">
                        <div class="flex flex-col items-center gap-3">
                            <div class="animate-spin rounded-full h-10 w-10 border-2 border-white/30 border-t-[#00A8E1]" />
                            <p class="text-sm text-white/60">Cargando…</p>
                        </div>
                    </div>
                ) : catalog.value ? (
                    <div>
                        {shouldShowCarousel.value && (
                            <HomeCarousel
                                items={bannerItems.value}
                                loading={loading.value}
                                onPlay={playContent}
                                onToggleCollection={toggleCollection}
                                onShowInfo={showInfo}
                                onToggleLike={toggleLike}
                                onToggleDislike={toggleDislike}
                            />
                        )}

                        <section id="catalog-content" class="pb-8">
                            {sections.value.map((section: any) => {
                                if (!section.content?.length) return null;

                                return (
                                    <ContentRow
                                        key={section.title}
                                        title={section.title}
                                        items={section.content}
                                        itemType="landscape"
                                        sectionKind={section.section_kind}
                                    />
                                );
                            })}
                        </section>

                        {!sections.value.some((section: any) => section.content?.length) && (
                            <div class="px-4 py-16 text-center text-white/55 sm:px-6 md:px-8 lg:px-12">
                                <p>No hay contenido disponible en esta sección todavía.</p>
                            </div>
                        )}
                    </div>
                ) : (
                    <div class="px-4 py-16 text-center text-white/55">No se pudo cargar esta sección.</div>
                )}

                <PluginOutlet name="catalog:bottom" context={{ type: props.title }} />
            </main>
        );
    },
});
