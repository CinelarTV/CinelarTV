<template>
  <div class="people-page">
    <div class="people-header">
      <div>
        <h2 class="people-title">Personas</h2>
        <p class="people-subtitle">{{ total }} personas en el catálogo</p>
      </div>
      <button class="people-btn people-btn--primary" @click="openCreate">
        <PlusIcon :size="16" /> Nueva persona
      </button>
    </div>

    <div class="people-filters">
      <div class="people-search">
        <SearchIcon :size="16" class="people-search__icon" />
        <input
          v-model="searchQuery"
          class="people-input"
          type="text"
          placeholder="Buscar por nombre…"
        />
      </div>
      <select v-model="sourceFilter" class="people-select">
        <option value="">Todas las fuentes</option>
        <option value="manual">Manuales</option>
        <option value="tmdb">Desde TMDB</option>
      </select>
      <select v-model="avatarFilter" class="people-select">
        <option value="">Con/sin foto</option>
        <option value="with">Con foto</option>
        <option value="without">Sin foto</option>
      </select>
      <button class="people-btn" :disabled="loading" @click="fetchPeople">
        <RefreshCwIcon :size="14" :class="{ 'spin': loading }" /> Actualizar
      </button>
    </div>

    <div v-if="loading" class="people-empty">Cargando…</div>
    <div v-else-if="people.length === 0" class="people-empty">
      No se encontraron personas con estos filtros.
    </div>

    <div v-else class="people-grid">
      <article v-for="person in people" :key="person.id" class="person-card">
        <div class="person-card__avatar">
          <img v-if="avatarSrc(person)" :src="avatarSrc(person)" :alt="person.name" loading="lazy" />
          <UserIcon v-else :size="28" class="person-card__avatar-placeholder" />
        </div>
        <div class="person-card__body">
          <h3 class="person-card__name">{{ person.name }}</h3>
          <p class="person-card__meta">
            {{ person.known_for_department || 'Acting' }}
            <span v-if="person.place_of_birth">· {{ person.place_of_birth }}</span>
          </p>
          <p class="person-card__bio" v-if="person.biography">{{ person.biography }}</p>
          <div class="person-card__badges">
            <span class="people-badge" :class="person.tmdb_id ? 'people-badge--tmdb' : 'people-badge--manual'">
              {{ person.tmdb_id ? `TMDB #${person.tmdb_id}` : 'Manual' }}
            </span>
            <span v-if="person.birthday" class="people-badge">🎂 {{ person.birthday }}</span>
          </div>
        </div>
        <button class="people-btn people-btn--small" @click="openEdit(person)">
          <Edit3Icon :size="14" /> Editar
        </button>
      </article>
    </div>

    <div class="people-pagination" v-if="total > perPage">
      <button class="people-btn" :disabled="page <= 1 || loading" @click="changePage(page - 1)">Anterior</button>
      <span>Página {{ page }} de {{ totalPages }}</span>
      <button class="people-btn" :disabled="page >= totalPages || loading" @click="changePage(page + 1)">Siguiente</button>
    </div>

    <!-- Create / edit -->
    <div v-if="editing" class="people-modal-backdrop" @click.self="closeForm">
      <div class="people-modal">
        <div class="people-modal__header">
          <h3>{{ isNew ? 'Nueva persona' : 'Editar persona' }}</h3>
          <button class="people-btn people-btn--small" @click="closeForm">Cerrar</button>
        </div>

        <div class="people-form__avatar-row">
          <div class="person-card__avatar person-card__avatar--lg">
            <img v-if="formAvatarSrc" :src="formAvatarSrc" :alt="form.name" />
            <UserIcon v-else :size="28" class="person-card__avatar-placeholder" />
          </div>
          <div class="people-form__avatar-actions">
            <label class="people-btn people-btn--small people-btn--file">
              {{ isNew ? 'Elegir foto…' : 'Subir foto' }}
              <input type="file" accept="image/*" hidden @change="onFormAvatarChange" />
            </label>
            <button
              v-if="!isNew && form.profile_path"
              class="people-btn people-btn--small"
              :disabled="syncingAvatar"
              @click="syncAvatar"
            >
              {{ syncingAvatar ? 'Descargando…' : 'Descargar de TMDB' }}
            </button>
            <button
              v-if="!isNew && (form.avatar_url || form.profile_path)"
              class="people-btn people-btn--small people-btn--danger"
              @click="removeAvatar"
            >
              Quitar foto
            </button>
            <p class="people-form__hint" v-if="isNew && pendingAvatarFile">
              Foto seleccionada: {{ pendingAvatarFile.name }} (se subirá al guardar)
            </p>
          </div>
        </div>

        <div class="people-form">
          <label class="people-field people-field--full">
            Nombre *
            <input v-model="form.name" class="people-input" type="text" placeholder="Nombre completo" />
          </label>
          <label class="people-field">
            Departamento
            <select v-model="form.known_for_department" class="people-select">
              <option value="Acting">Acting</option>
              <option value="Directing">Directing</option>
              <option value="Writing">Writing</option>
              <option value="Production">Production</option>
              <option value="Camera">Camera</option>
              <option value="Sound">Sound</option>
              <option value="Art">Art</option>
              <option value="">Otro</option>
            </select>
          </label>
          <label class="people-field">
            TMDB ID
            <input v-model="form.tmdb_id" class="people-input" type="number" placeholder="Opcional" />
          </label>
          <label class="people-field people-field--full">
            Ruta de foto en TMDB (profile_path)
            <input v-model="form.profile_path" class="people-input" type="text" placeholder="/abc123.jpg o URL completa" />
          </label>
          <label class="people-field">
            Fecha de nacimiento
            <input v-model="form.birthday" class="people-input" type="date" />
          </label>
          <label class="people-field">
            Fecha de fallecimiento
            <input v-model="form.deathday" class="people-input" type="date" />
          </label>
          <label class="people-field">
            Lugar de nacimiento
            <input v-model="form.place_of_birth" class="people-input" type="text" />
          </label>
          <label class="people-field">
            Género
            <select v-model="form.gender" class="people-select">
              <option :value="null">Sin especificar</option>
              <option :value="1">Femenino</option>
              <option :value="2">Masculino</option>
              <option :value="3">No binario</option>
              <option :value="0">Desconocido</option>
            </select>
          </label>
          <label class="people-field">
            Popularidad (TMDB)
            <input v-model="form.popularity" class="people-input" type="number" step="0.1" min="0" />
          </label>
          <label class="people-field people-field--full">
            Biografía
            <textarea v-model="form.biography" class="people-input" rows="4" placeholder="Biografía breve…"></textarea>
          </label>
        </div>

        <div v-if="!isNew" class="people-merge">
          <h4>Fusionar duplicado</h4>
          <p class="people-form__hint">
            Mueve el reparto de esta persona a otra existente, rellena huecos y elimina este registro.
          </p>
          <div class="people-merge__row">
            <input
              v-model="mergeQuery"
              class="people-input"
              type="text"
              placeholder="Buscar persona destino…"
              @input="searchMergeTargets"
            />
            <button class="people-btn people-btn--danger" :disabled="!mergeTargetId || merging" @click="mergePerson">
              {{ merging ? 'Fusionando…' : 'Fusionar en la seleccionada' }}
            </button>
          </div>
          <div v-if="mergeResults.length" class="people-merge__results">
            <label v-for="candidate in mergeResults" :key="candidate.id" class="people-merge__option">
              <input type="radio" v-model="mergeTargetId" :value="candidate.id" />
              <img v-if="avatarSrc(candidate)" :src="avatarSrc(candidate)" :alt="candidate.name" class="people-merge__thumb" />
              <UserIcon v-else :size="16" />
              <span>{{ candidate.name }}</span>
              <span class="people-badge" :class="candidate.tmdb_id ? 'people-badge--tmdb' : 'people-badge--manual'">
                {{ candidate.tmdb_id ? `TMDB #${candidate.tmdb_id}` : 'Manual' }}
              </span>
            </label>
          </div>
        </div>

        <div class="people-modal__footer">
          <button v-if="!isNew" class="people-btn people-btn--danger" @click="deletePerson">Eliminar persona</button>
          <span class="people-modal__spacer"></span>
          <button class="people-btn" @click="closeForm">Cancelar</button>
          <button class="people-btn people-btn--primary" :disabled="saving || !form.name?.trim()" @click="savePerson">
            {{ saving ? 'Guardando…' : 'Guardar' }}
          </button>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup>
import { ref, computed, onMounted, watch } from 'vue';
import { PlusIcon, SearchIcon, RefreshCwIcon, Edit3Icon, UserIcon } from 'lucide-vue-next';
import { ajax } from '../../../lib/Ajax';
import { toast } from 'vue3-toastify';

const people = ref([]);
const loading = ref(false);
const searchQuery = ref('');
const sourceFilter = ref('');
const avatarFilter = ref('');
const page = ref(1);
const perPage = ref(25);
const total = ref(0);

const editing = ref(false);
const isNew = ref(false);
const saving = ref(false);
const syncingAvatar = ref(false);
const pendingAvatarFile = ref(null);
const mergeQuery = ref('');
const mergeResults = ref([]);
const mergeTargetId = ref(null);
const merging = ref(false);

const blankForm = () => ({
  id: null,
  name: '',
  known_for_department: 'Acting',
  tmdb_id: null,
  profile_path: '',
  biography: '',
  birthday: '',
  deathday: '',
  place_of_birth: '',
  gender: null,
  popularity: null,
  avatar_url: null,
});
const form = ref(blankForm());

const totalPages = computed(() => Math.max(1, Math.ceil(total.value / perPage.value)));

const avatarSrc = (person) => {
  if (!person) return null;
  if (person.avatar_url) return person.avatar_url;
  if (!person.profile_path) return null;
  if (person.profile_path.startsWith('http')) return person.profile_path;
  const path = person.profile_path.startsWith('/') ? person.profile_path : `/${person.profile_path}`;
  return `https://image.tmdb.org/t/p/w185${path}`;
};

const formAvatarSrc = computed(() => avatarSrc(form.value));

const buildParams = () => {
  const params = { page: page.value, per_page: perPage.value };
  if (searchQuery.value.trim()) params.q = searchQuery.value.trim();
  if (sourceFilter.value === 'manual') params.manual = '1';
  if (sourceFilter.value === 'tmdb') params.source = 'tmdb';
  if (avatarFilter.value) params.avatar = avatarFilter.value;
  return params;
};

const fetchPeople = async () => {
  loading.value = true;
  try {
    const { data } = await ajax.get('/admin/content-manager/people', { params: buildParams() });
    people.value = data.data || [];
    total.value = data.meta?.total ?? people.value.length;
    perPage.value = data.meta?.per_page ?? perPage.value;
  } catch (error) {
    console.error('Failed to fetch people:', error);
    toast.error('Error al cargar las personas');
  } finally {
    loading.value = false;
  }
};

const changePage = (next) => {
  page.value = next;
  fetchPeople();
};

let searchTimer = null;
watch([searchQuery, sourceFilter, avatarFilter], () => {
  clearTimeout(searchTimer);
  searchTimer = setTimeout(() => {
    page.value = 1;
    fetchPeople();
  }, 400);
});

const openCreate = () => {
  isNew.value = true;
  form.value = blankForm();
  pendingAvatarFile.value = null;
  mergeQuery.value = '';
  mergeResults.value = [];
  mergeTargetId.value = null;
  editing.value = true;
};

const openEdit = (person) => {
  isNew.value = false;
  form.value = { ...blankForm(), ...person };
  pendingAvatarFile.value = null;
  mergeQuery.value = '';
  mergeResults.value = [];
  mergeTargetId.value = null;
  editing.value = true;
};

const closeForm = () => {
  editing.value = false;
};

const cleanPayload = () => ({
  name: form.value.name.trim(),
  known_for_department: form.value.known_for_department || null,
  tmdb_id: form.value.tmdb_id ? Number(form.value.tmdb_id) : null,
  profile_path: form.value.profile_path?.trim() || null,
  biography: form.value.biography?.trim() || null,
  birthday: form.value.birthday || null,
  deathday: form.value.deathday || null,
  place_of_birth: form.value.place_of_birth?.trim() || null,
  gender: form.value.gender === null || form.value.gender === '' ? null : Number(form.value.gender),
  popularity: form.value.popularity === null || form.value.popularity === '' ? null : Number(form.value.popularity),
});

const uploadAvatar = async (personId, file) => {
  const body = new FormData();
  body.append('avatar', file);
  await ajax.post(`/admin/content-manager/people/${personId}/avatar`, body);
};

const savePerson = async () => {
  if (saving.value || !form.value.name?.trim()) return;
  saving.value = true;
  try {
    let savedId = form.value.id;
    if (isNew.value) {
      const { data } = await ajax.post('/admin/content-manager/people', { person: cleanPayload() });
      savedId = data.data.id;
      toast.success('Persona creada');
    } else {
      await ajax.put(`/admin/content-manager/people/${form.value.id}`, { person: cleanPayload() });
      toast.success('Persona actualizada');
    }

    if (pendingAvatarFile.value && savedId) {
      await uploadAvatar(savedId, pendingAvatarFile.value);
      toast.info('Foto en proceso (se aplicará en unos segundos)');
      pendingAvatarFile.value = null;
    }

    editing.value = false;
    await fetchPeople();
  } catch (error) {
    console.error('Failed to save person:', error);
    toast.error('Error al guardar la persona');
  } finally {
    saving.value = false;
  }
};

const onFormAvatarChange = async (event) => {
  const file = event.target.files?.[0];
  if (!file) return;
  if (isNew.value) {
    pendingAvatarFile.value = file;
    toast.info(`Foto seleccionada: ${file.name} (se subirá al guardar)`);
  } else {
    try {
      await uploadAvatar(form.value.id, file);
      toast.success('Foto en proceso (se aplicará en unos segundos)');
      setTimeout(fetchPeople, 3000);
    } catch (error) {
      console.error('Failed to upload avatar:', error);
      toast.error('Error al subir la foto');
    }
  }
  event.target.value = '';
};

const removeAvatar = async () => {
  if (!confirm('¿Quitar la foto de esta persona?')) return;
  try {
    await ajax.delete(`/admin/content-manager/people/${form.value.id}/avatar`);
    toast.success('Foto eliminada');
    editing.value = false;
    await fetchPeople();
  } catch (error) {
    console.error('Failed to remove avatar:', error);
    toast.error('Error al quitar la foto');
  }
};

const syncAvatar = async () => {
  syncingAvatar.value = true;
  try {
    await ajax.post(`/admin/content-manager/people/${form.value.id}/sync-avatar`);
    toast.success('Descarga de foto en proceso');
    setTimeout(fetchPeople, 3000);
  } catch (error) {
    console.error('Failed to sync avatar:', error);
    toast.error('Error al descargar la foto de TMDB');
  } finally {
    syncingAvatar.value = false;
  }
};

const deletePerson = async () => {
  if (!confirm(`¿Eliminar a "${form.value.name}"? Se quitará también de los repartos en los que aparezca.`)) return;
  try {
    await ajax.delete(`/admin/content-manager/people/${form.value.id}`);
    toast.success('Persona eliminada');
    editing.value = false;
    await fetchPeople();
  } catch (error) {
    console.error('Failed to delete person:', error);
    toast.error('Error al eliminar la persona');
  }
};

let mergeTimer = null;
const searchMergeTargets = () => {
  clearTimeout(mergeTimer);
  mergeTimer = setTimeout(async () => {
    const q = mergeQuery.value.trim();
    if (!q) {
      mergeResults.value = [];
      return;
    }
    try {
      const { data } = await ajax.get('/admin/content-manager/people', { params: { q, per_page: 10 } });
      mergeResults.value = (data.data || []).filter((p) => p.id !== form.value.id);
    } catch (error) {
      console.error('Failed to search merge targets:', error);
    }
  }, 300);
};

const mergePerson = async () => {
  if (!mergeTargetId.value || merging.value) return;
  const target = mergeResults.value.find((p) => p.id === mergeTargetId.value);
  if (!confirm(`¿Fusionar "${form.value.name}" en "${target?.name}"? Esta persona se eliminará y su reparto pasará a la persona destino.`)) return;
  merging.value = true;
  try {
    await ajax.post(`/admin/content-manager/people/${form.value.id}/merge`, { target_id: mergeTargetId.value });
    toast.success('Personas fusionadas');
    editing.value = false;
    await fetchPeople();
  } catch (error) {
    console.error('Failed to merge people:', error);
    toast.error('Error al fusionar las personas');
  } finally {
    merging.value = false;
  }
};

onMounted(fetchPeople);
</script>

<style scoped>
.people-page { padding: 4px 0 24px; }
.people-header { display: flex; justify-content: space-between; align-items: flex-start; gap: 16px; margin-bottom: 16px; }
.people-title { font-size: 1.25rem; font-weight: 600; margin: 0; }
.people-subtitle { color: #9aa0a6; font-size: .85rem; margin: 4px 0 0; }
.people-filters { display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 16px; }
.people-search { position: relative; flex: 1 1 240px; }
.people-search__icon { position: absolute; left: 10px; top: 50%; transform: translateY(-50%); color: #9aa0a6; }
.people-search .people-input { padding-left: 32px; }
.people-input, .people-select {
  width: 100%;
  background: rgba(255,255,255,.06);
  border: 1px solid rgba(255,255,255,.12);
  border-radius: 8px;
  color: #fff;
  font-size: .85rem;
  padding: 8px 10px;
}
.people-select { width: auto; }
.people-filters .people-select { flex: 0 1 auto; }
.people-btn {
  display: inline-flex; align-items: center; gap: 6px;
  background: rgba(255,255,255,.08);
  border: 1px solid rgba(255,255,255,.14);
  border-radius: 8px;
  color: #fff;
  font-size: .82rem;
  padding: 8px 12px;
  cursor: pointer;
}
.people-btn:disabled { opacity: .45; cursor: default; }
.people-btn--primary { background: #2f6fed; border-color: #2f6fed; }
.people-btn--danger { background: rgba(239,68,68,.12); border-color: rgba(239,68,68,.35); color: #fca5a5; }
.people-btn--small { font-size: .75rem; padding: 6px 10px; }
.people-btn--file { cursor: pointer; }
.spin { animation: people-spin 1s linear infinite; }
@keyframes people-spin { to { transform: rotate(360deg); } }
.people-empty { color: #9aa0a6; padding: 32px 0; text-align: center; }
.people-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(240px, 1fr));
  gap: 12px;
}
.person-card {
  display: flex; flex-direction: column; gap: 8px;
  background: rgba(255,255,255,.04);
  border: 1px solid rgba(255,255,255,.08);
  border-radius: 12px;
  padding: 12px;
}
.person-card__avatar {
  width: 56px; height: 56px; border-radius: 50%;
  overflow: hidden; background: rgba(255,255,255,.08);
  display: flex; align-items: center; justify-content: center; flex-shrink: 0;
}
.person-card__avatar--lg { width: 72px; height: 72px; }
.person-card__avatar img { width: 100%; height: 100%; object-fit: cover; }
.person-card__avatar-placeholder { color: rgba(255,255,255,.35); }
.person-card__body { flex: 1; min-width: 0; }
.person-card__name { font-size: .95rem; font-weight: 600; margin: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.person-card__meta { color: #9aa0a6; font-size: .78rem; margin: 2px 0 0; }
.person-card__bio {
  color: rgba(255,255,255,.75); font-size: .78rem; line-height: 1.4; margin: 6px 0 0;
  display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden;
}
.person-card__badges { display: flex; flex-wrap: wrap; gap: 6px; margin-top: 8px; }
.people-badge {
  font-size: .65rem; padding: 2px 8px; border-radius: 999px;
  background: rgba(255,255,255,.1); color: rgba(255,255,255,.8);
}
.people-badge--tmdb { background: rgba(1,180,228,.18); color: #7dd3fc; }
.people-badge--manual { background: rgba(245,158,11,.18); color: #fcd34d; }
.people-pagination { display: flex; align-items: center; gap: 12px; justify-content: center; margin-top: 20px; color: #9aa0a6; font-size: .85rem; }
.people-modal-backdrop {
  position: fixed; inset: 0; z-index: 50;
  background: rgba(0,0,0,.65);
  display: flex; align-items: flex-start; justify-content: center;
  overflow-y: auto; padding: 24px 12px;
}
.people-modal {
  width: min(680px, 100%);
  background: #16181d;
  border: 1px solid rgba(255,255,255,.12);
  border-radius: 14px;
  padding: 20px;
}
.people-modal__header { display: flex; justify-content: space-between; align-items: center; margin-bottom: 16px; }
.people-modal__header h3 { margin: 0; font-size: 1.05rem; }
.people-modal__footer { display: flex; align-items: center; gap: 8px; margin-top: 20px; }
.people-modal__spacer { flex: 1; }
.people-form__avatar-row { display: flex; gap: 14px; align-items: center; margin-bottom: 16px; }
.people-form__avatar-actions { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
.people-form__hint { color: #9aa0a6; font-size: .75rem; width: 100%; margin: 0; }
.people-form { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; }
.people-field { display: flex; flex-direction: column; gap: 6px; font-size: .78rem; color: #c9ced6; }
.people-field--full { grid-column: 1 / -1; }
.people-field textarea.people-input { resize: vertical; }
.people-merge { margin-top: 20px; border-top: 1px solid rgba(255,255,255,.1); padding-top: 16px; }
.people-merge h4 { margin: 0 0 4px; font-size: .9rem; }
.people-merge__row { display: flex; gap: 8px; margin-top: 10px; }
.people-merge__row .people-input { flex: 1; }
.people-merge__results { display: flex; flex-direction: column; gap: 6px; margin-top: 10px; }
.people-merge__option {
  display: flex; align-items: center; gap: 8px;
  background: rgba(255,255,255,.05);
  border: 1px solid rgba(255,255,255,.08);
  border-radius: 8px; padding: 6px 10px; font-size: .82rem; cursor: pointer;
}
.people-merge__thumb { width: 28px; height: 28px; border-radius: 50%; object-fit: cover; }
@media (max-width: 640px) { .people-form { grid-template-columns: 1fr; } }
</style>
