import { defineComponent, onMounted, ref } from 'vue';
import { useHead } from 'unhead';
import { RouterLink } from 'vue-router';
import { toast } from 'vue-sonner';
import { ajax } from '../lib/Ajax';
import CIcon from '../components/c-icon.vue';
import HistoryEntryCard, { type HistoryItem } from '../components/HistoryEntryCard';

export default defineComponent({
    name: 'WatchHistory',
    setup() {
        const items = ref<HistoryItem[]>([]);
        const page = ref(1);
        const totalPages = ref(0);
        const loading = ref(true);
        const loadingMore = ref(false);

        useHead({ title: 'Historial de reproducción' });

        const loadPage = async (targetPage: number, append = false) => {
            try {
                if (append) loadingMore.value = true;
                else loading.value = true;

                const response = await ajax.get('/history.json', {
                    params: { page: targetPage, per_page: 24 },
                });
                const data = response.data;
                items.value = append ? [...items.value, ...(data.data || [])] : (data.data || []);
                page.value = data.meta?.page || targetPage;
                totalPages.value = data.meta?.total_pages || 0;
            } catch (error) {
                console.error('Error loading watch history:', error);
                toast.error('No se pudo cargar el historial');
            } finally {
                loading.value = false;
                loadingMore.value = false;
            }
        };

        onMounted(() => loadPage(1));

        const hideFromHistory = async (item: HistoryItem) => {
            if (!window.confirm(`¿Ocultar ${item.title} del historial de este perfil?`)) return;

            try {
                await ajax.delete(`/history/${item.id}.json`);
                items.value = items.value.filter(candidate =>
                    candidate.content_id !== item.content_id || candidate.episode_id !== item.episode_id
                );
                toast.success('Se ocultó del historial de este perfil');
            } catch (error) {
                console.error('Error hiding history entry:', error);
                toast.error('No se pudo ocultar del historial');
            }
        };

        return () => (
            <main class="min-h-screen px-4 pb-16 pt-8 text-white sm:px-6 md:px-8 lg:px-12">
                <header class="mb-8">
                    <h1 class="text-3xl font-semibold tracking-tight sm:text-4xl">Historial</h1>
                </header>

                {loading.value ? (
                    <div class="flex min-h-[35vh] items-center justify-center text-white/55">Cargando historial…</div>
                ) : items.value.length === 0 ? (
                    <section class="flex min-h-[35vh] flex-col items-center justify-center rounded-2xl border border-white/10 bg-white/[0.03] px-6 text-center">
                        <div class="mb-4 flex h-14 w-14 items-center justify-center rounded-full bg-white/10 text-white/70" aria-hidden="true">
                            <CIcon icon="clock" size={24} />
                        </div>
                        <h2 class="text-xl font-medium">Aún no hay reproducciones</h2>
                        <p class="mt-2 max-w-md text-sm text-white/55">Empieza a ver una película o serie y aparecerá aquí.</p>
                        <RouterLink to="/explore/browse" class="mt-6 rounded-lg bg-white px-4 py-2 text-sm font-semibold text-black transition hover:bg-white/85">Explorar contenido</RouterLink>
                    </section>
                ) : (
                    <>
                        <section class="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3 2xl:grid-cols-4" aria-label="Historial">
                            {items.value.map(item => (
                                <HistoryEntryCard
                                    key={item.id}
                                    item={item}
                                    onHide={hideFromHistory}
                                />
                            ))}
                        </section>

                        {page.value < totalPages.value && (
                            <div class="mt-8 flex justify-center">
                                <button
                                    type="button"
                                    disabled={loadingMore.value}
                                    onClick={() => loadPage(page.value + 1, true)}
                                    class="rounded-lg border border-white/15 px-5 py-2.5 text-sm font-medium text-white transition hover:bg-white/10 disabled:opacity-50"
                                >
                                    {loadingMore.value ? 'Cargando…' : 'Cargar más'}
                                </button>
                            </div>
                        )}
                    </>
                )}
            </main>
        );
    },
});
