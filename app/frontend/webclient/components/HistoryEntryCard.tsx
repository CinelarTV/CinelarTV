import { defineComponent, PropType } from 'vue';
import { useRouter } from 'vue-router';
import CButton from './forms/c-button';
import ResponsiveImage from './ResponsiveImage';

export type HistoryItem = {
    id: string;
    content_id: string;
    title: string;
    year?: number;
    banner?: string;
    poster?: string;
    images?: Record<string, any>;
    watched_at: string;
    duration: number;
    watch_percentage: number;
    completed: boolean;
    episode_id?: string | null;
    episode_title?: string | null;
    season_number?: number | null;
    play_path: string;
};

export default defineComponent({
    name: 'HistoryEntryCard',
    props: {
        item: {
            type: Object as PropType<HistoryItem>,
            required: true,
        },
    },
    emits: ['hide'],
    setup(props, { emit }) {
        const router = useRouter();

        const progressPercent = () =>
            Math.min(100, Math.max(0, Math.round(Number(props.item.watch_percentage) || 0)));

        const formatDate = () => {
            if (!props.item.watched_at) return '';
            return new Intl.DateTimeFormat(undefined, {
                dateStyle: 'medium',
                timeStyle: 'short',
            }).format(new Date(props.item.watched_at));
        };

        return () => (
            <article class="group overflow-hidden rounded-xl border border-white/10 bg-[#15171b] transition hover:border-white/20">
                <RouterLink to={`/contents/${props.item.content_id}`} class="relative block aspect-video overflow-hidden bg-white/5">
                    <ResponsiveImage
                        images={props.item.images}
                        type="backdrop"
                        fallback={props.item.banner || props.item.poster || ''}
                        alt={props.item.title}
                        class="h-full w-full object-cover transition duration-300 group-hover:scale-[1.03]"
                    />
                    <div class="absolute inset-0 bg-gradient-to-t from-black/75 via-transparent to-transparent" />
                    <div class="absolute inset-x-0 bottom-0 flex items-end justify-between gap-3 p-4">
                        <div class="min-w-0">
                            <h2 class="truncate text-lg font-semibold">{props.item.title}</h2>
                            {props.item.episode_title && (
                                <p class="mt-1 truncate text-sm text-white/75">
                                    {props.item.season_number ? `T${props.item.season_number} · ` : ''}{props.item.episode_title}
                                </p>
                            )}
                        </div>
                        <span class="shrink-0 rounded-full bg-black/55 px-2.5 py-1 text-xs text-white/80 backdrop-blur">
                            {props.item.completed ? 'Visto' : `${progressPercent()}%`}
                        </span>
                    </div>
                </RouterLink>

                <div class="p-4">
                    <div class="mb-3 flex items-center justify-between gap-3 text-xs text-white/50">
                        <span>{formatDate()}</span>
                        {props.item.year && <span>{props.item.year}</span>}
                    </div>
                    {!props.item.completed && props.item.duration > 0 && (
                        <div class="mb-4 h-1 overflow-hidden rounded-full bg-white/10" aria-label={`${progressPercent()}% visto`}>
                            <div class="h-full rounded-full bg-sky-400" style={{ width: `${progressPercent()}%` }} />
                        </div>
                    )}
                    <div class="flex items-center gap-2">
                        <CButton
                            variant="primary"
                            icon="play"
                            class="min-w-0 flex-1 !rounded-lg"
                            aria-label={`${props.item.completed ? 'Ver de nuevo' : 'Continuar'}: ${props.item.title}`}
                            onClick={() => router.push(props.item.play_path)}
                        >
                            {props.item.completed ? 'Ver de nuevo' : 'Continuar'}
                        </CButton>
                        <CButton
                            variant="ghost"
                            icon="trash2"
                            class="!p-2"
                            aria-label={`Ocultar ${props.item.title} del historial`}
                            title="Ocultar del historial"
                            onClick={() => emit('hide', props.item)}
                        />
                    </div>
                </div>
            </article>
        );
    },
});
