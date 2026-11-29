@extends('layouts.admin')

@section('title', 'Tampilan & Branding Aplikasi')
@section('page_title', 'Tampilan & Branding')

@section('content')
@php
    $activeAppBanners = $ketokAppBanners->where('aktif', true)->values();
    $tautanLabels = [
        'cari_jasa' => 'Cari Jasa',
        'jasa_populer' => 'Jasa Populer',
        'semua_kategori' => 'Semua Kategori',
        'tips_artikel' => 'Tips & Artikel',
        'none' => 'Tanpa Aksi',
    ];
    $bannerMap = $ketokAppBanners->concat($ketokMitraBanners)->keyBy('id_banner')->map(function ($b) {
        return [
            'id_banner' => $b->id_banner,
            'tipe_app' => $b->tipe_app,
            'judul' => $b->judul ?? '',
            'subjudul' => $b->subjudul ?? '',
            'gambar_url' => $b->gambar_url,
            'tautan_tujuan' => $b->tautan_tujuan ?: 'cari_jasa',
            'urutan' => $b->urutan,
            'aktif' => (bool) $b->aktif,
        ];
    });
    $activeAppBannerSlides = $activeAppBanners->map(function ($b) {
        return [
            'id_banner' => $b->id_banner,
            'judul' => $b->judul ?? 'Banner Promosi',
            'gambar_url' => $b->gambar_url,
        ];
    })->values();
@endphp

<script>
    window.__ketokBanners = @json($bannerMap);
    window.__ketokActiveAppBanners = @json($activeAppBannerSlides);
</script>

<div class="space-y-6" x-data="{ 
    activeTab: '{{ session('active_tab', 'ketok_app') }}',
    
    // Preview states for Ketok App
    appLogoPreview: '{{ $ketokAppConfig->logo_url ? url($ketokAppConfig->logo_url) : asset('ketok.png') }}',
    appBannerSlides: window.__ketokActiveAppBanners || [],
    appBannerSlideIndex: 0,
    appNama: '{{ addslashes($ketokAppConfig->nama_aplikasi) }}',
    appTagline: '{{ addslashes($ketokAppConfig->tagline ?? '') }}',
    appCs: '{{ addslashes($ketokAppConfig->kontak_cs ?? '') }}',
    appEmail: '{{ addslashes($ketokAppConfig->email_bantuan ?? '') }}',
    appVersi: '{{ addslashes($ketokAppConfig->versi_aplikasi ?? '1.0.0') }}',
    appMaintenance: {{ $ketokAppConfig->status_maintenance ? 'true' : 'false' }},

    // Preview states for Ketok Mitra
    mitraLogoPreview: '{{ $ketokMitraConfig->logo_url ? url($ketokMitraConfig->logo_url) : asset('ketok.png') }}',
    mitraBannerPreview: '{{ $ketokMitraConfig->banner_promo_url ? url($ketokMitraConfig->banner_promo_url) : '' }}',
    mitraNama: '{{ addslashes($ketokMitraConfig->nama_aplikasi) }}',
    mitraTagline: '{{ addslashes($ketokMitraConfig->tagline ?? '') }}',
    mitraCs: '{{ addslashes($ketokMitraConfig->kontak_cs ?? '') }}',
    mitraEmail: '{{ addslashes($ketokMitraConfig->email_bantuan ?? '') }}',
    mitraVersi: '{{ addslashes($ketokMitraConfig->versi_aplikasi ?? '1.0.0') }}',
    mitraMaintenance: {{ $ketokMitraConfig->status_maintenance ? 'true' : 'false' }},

    // Modal Banner CRUD
    bannerModalOpen: false,
    bannerModalMode: 'add',
    bannerFormAction: '{{ route('admin.tampilan_aplikasi.banners.store', 'ketok_app') }}',
    bannerJudul: '',
    bannerTautan: 'cari_jasa',
    bannerUrutan: {{ ($ketokAppBanners->max('urutan') ?? 0) + 1 }},
    bannerAktif: true,
    bannerPreview: '',
    bannerUrlInput: '',
    bannerDataUri: '',
    bannerCompressing: false,

    openAddBanner(tipe) {
        this.bannerModalMode = 'add';
        this.bannerFormAction = '{{ url('admin/tampilan-aplikasi') }}/' + tipe + '/banners';
        this.bannerJudul = '';
        this.bannerTautan = 'cari_jasa';
        this.bannerUrutan = {{ ($ketokAppBanners->max('urutan') ?? 0) + 1 }};
        this.bannerAktif = true;
        this.bannerPreview = '';
        this.bannerUrlInput = '';
        this.bannerDataUri = '';
        this.bannerCompressing = false;
        if (this.$refs.bannerFileInput) this.$refs.bannerFileInput.value = '';
        this.bannerModalOpen = true;
    },

    openEditBanner(id) {
        const b = (window.__ketokBanners || {})[id];
        if (!b) return;
        this.bannerModalMode = 'edit';
        this.bannerFormAction = '{{ url('admin/tampilan-aplikasi/banners') }}/' + id;
        this.bannerJudul = b.judul || '';
        this.bannerTautan = b.tautan_tujuan || 'cari_jasa';
        this.bannerUrutan = b.urutan ?? 1;
        this.bannerAktif = !!b.aktif;
        this.bannerPreview = b.gambar_url || '';
        this.bannerUrlInput = (b.gambar_url && b.gambar_url.startsWith('http')) ? b.gambar_url : '';
        this.bannerDataUri = '';
        this.bannerCompressing = false;
        if (this.$refs.bannerFileInput) this.$refs.bannerFileInput.value = '';
        this.bannerModalOpen = true;
    },

    handleModalBannerFile(event) {
        const file = event.target.files[0];
        if (!file) return;
        this.bannerCompressing = true;
        const reader = new FileReader();
        reader.onload = (e) => {
            const rawDataUrl = e.target.result;
            const img = new Image();
            img.onload = () => {
                const maxW = 1280;
                let w = img.naturalWidth || maxW;
                let h = img.naturalHeight || 560;
                if (w > maxW) {
                    h = Math.round((h * maxW) / w);
                    w = maxW;
                }
                const canvas = document.createElement('canvas');
                canvas.width = w;
                canvas.height = h;
                const ctx = canvas.getContext('2d');
                ctx.drawImage(img, 0, 0, w, h);
                const compressed = canvas.toDataURL('image/jpeg', 0.85);
                this.bannerPreview = compressed;
                this.bannerDataUri = compressed;
                this.bannerUrlInput = '';
                this.bannerCompressing = false;
            };
            img.onerror = () => {
                this.bannerPreview = rawDataUrl;
                this.bannerDataUri = rawDataUrl;
                this.bannerCompressing = false;
            };
            img.src = rawDataUrl;
        };
        reader.readAsDataURL(file);
    },

    handleLogoChange(event, target) {
        const file = event.target.files[0];
        if (file) {
            const reader = new FileReader();
            reader.onload = (e) => {
                if (target === 'app') this.appLogoPreview = e.target.result;
                if (target === 'mitra') this.mitraLogoPreview = e.target.result;
            };
            reader.readAsDataURL(file);
        }
    },

    handleBannerChange(event, target) {
        const file = event.target.files[0];
        if (file) {
            const reader = new FileReader();
            reader.onload = (e) => {
                if (target === 'mitra') this.mitraBannerPreview = e.target.result;
            };
            reader.readAsDataURL(file);
        }
    }
}">

    <!-- Header & Tab Switcher -->
    <div class="bg-white p-5 rounded-2xl border border-brand-border shadow-xs flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4">
        <div>
            <h2 class="text-xl font-bold text-brand-text">Tampilan & Branding Aplikasi</h2>
            <p class="text-xs text-brand-muted mt-0.5">Kelola logo, banner promosi, identitas brand, dan kontak bantuan secara terpisah.</p>
        </div>

        <!-- Tab Pills (Ketok App vs Ketok Mitra) -->
        <div class="flex items-center p-1 bg-gray-100 rounded-2xl border border-brand-border shrink-0">
            <button type="button" 
                    @click="activeTab = 'ketok_app'"
                    :class="activeTab === 'ketok_app' ? 'bg-white text-brand-text font-bold shadow-xs' : 'text-brand-muted hover:text-brand-text font-medium'"
                    class="flex items-center gap-2 px-4 py-2 rounded-xl text-xs transition-all cursor-pointer">
                <i data-lucide="smartphone" class="w-4 h-4"></i>
                <span>Ketok App</span>
            </button>

            <button type="button" 
                    @click="activeTab = 'ketok_mitra'"
                    :class="activeTab === 'ketok_mitra' ? 'bg-white text-brand-text font-bold shadow-xs' : 'text-brand-muted hover:text-brand-text font-medium'"
                    class="flex items-center gap-2 px-4 py-2 rounded-xl text-xs transition-all cursor-pointer">
                <i data-lucide="hard-hat" class="w-4 h-4"></i>
                <span>Ketok Mitra</span>
            </button>
        </div>
    </div>

    <!-- ========================================================================= -->
    <!-- TAB 1: KETOK APP (PELANGGAN) -->
    <!-- ========================================================================= -->
    <div x-show="activeTab === 'ketok_app'" x-cloak class="grid grid-cols-1 lg:grid-cols-12 gap-6">
        <!-- Kolom Pratinjau (Mockup) -->
        <div class="lg:col-span-4 space-y-4">
            <div class="bg-white rounded-2xl border border-brand-border p-5 shadow-xs sticky top-24">
                <div class="flex items-center justify-between pb-3 border-b border-brand-border">
                    <span class="text-xs font-bold text-brand-text uppercase tracking-wider flex items-center gap-1.5">
                        <i data-lucide="eye" class="w-3.5 h-3.5 text-brand-muted"></i>
                        Pratinjau Ketok App
                    </span>
                    <span class="px-2 py-0.5 rounded-full text-[10px] font-bold"
                          :class="appMaintenance ? 'bg-rose-50 text-rose-700 border border-rose-200' : 'bg-emerald-50 text-emerald-700 border border-emerald-200'"
                          x-text="appMaintenance ? 'Maintenance' : 'Aktif'"></span>
                </div>

                <!-- Phone Screen Simulation -->
                <div class="mt-4 rounded-2xl border-2 border-brand-border bg-gray-50 p-4 shadow-inner space-y-4">
                    <!-- App Bar / Brand Header -->
                    <div class="bg-white rounded-xl p-3 border border-brand-border shadow-xs flex items-center gap-3">
                        <div class="w-12 h-12 rounded-xl bg-black border border-white/20 overflow-hidden flex items-center justify-center shrink-0 p-1">
                            <img :src="appLogoPreview" alt="Logo" class="w-full h-full object-contain">
                        </div>
                        <div class="min-w-0">
                            <p class="font-extrabold text-sm text-brand-text truncate" x-text="appNama || 'Ketok'"></p>
                            <p class="text-[10px] text-brand-muted truncate" x-text="appTagline || 'Solusi Cepat Tukang Pertukangan'"></p>
                        </div>
                    </div>

                    <!-- Banner Promo Preview -->
                    <div>
                        <div class="flex items-center justify-between mb-1">
                            <p class="text-[10px] font-bold text-brand-muted uppercase">Banner Beranda</p>
                            <span class="text-[10px] font-semibold text-brand-muted"
                                  x-text="appBannerSlides.length ? (appBannerSlideIndex + 1) + ' / ' + appBannerSlides.length + ' aktif' : 'Default'"></span>
                        </div>
                        <div class="rounded-xl overflow-hidden border border-brand-border bg-gray-200 aspect-[16/7] flex items-center justify-center relative">
                            <template x-if="appBannerSlides.length > 0">
                                <img :src="appBannerSlides[appBannerSlideIndex]?.gambar_url" alt="Banner" class="w-full h-full object-cover">
                            </template>
                            <div x-show="appBannerSlides.length === 0" class="text-center p-3 text-gray-500">
                                <i data-lucide="image" class="w-5 h-5 mx-auto mb-1 opacity-50"></i>
                                <span class="text-[10px] block">Pakai 3 banner default aplikasi</span>
                            </div>
                        </div>
                        <template x-if="appBannerSlides.length > 1">
                            <div class="flex items-center justify-center gap-1.5 mt-2">
                                <template x-for="(slide, idx) in appBannerSlides" :key="slide.id_banner">
                                    <button type="button"
                                            @click="appBannerSlideIndex = idx"
                                            :class="appBannerSlideIndex === idx ? 'w-4 bg-brand-primary' : 'w-1.5 bg-gray-300'"
                                            class="h-1.5 rounded-full transition-all cursor-pointer"></button>
                                </template>
                            </div>
                        </template>
                    </div>

                    <!-- Kontak & Info -->
                    <div class="p-3 bg-white rounded-xl border border-brand-border space-y-1.5 text-[11px]">
                        <div class="flex items-center justify-between text-brand-muted">
                            <span>WhatsApp CS:</span>
                            <span class="font-bold text-brand-text font-mono" x-text="appCs || '-'"></span>
                        </div>
                        <div class="flex items-center justify-between text-brand-muted">
                            <span>Email Bantuan:</span>
                            <span class="font-medium text-brand-text truncate ml-2" x-text="appEmail || '-'"></span>
                        </div>
                        <div class="flex items-center justify-between text-brand-muted pt-1 border-t border-brand-border">
                            <span>Versi Rilis:</span>
                            <span class="font-mono text-brand-text font-bold" x-text="'v' + (appVersi || '1.0.0')"></span>
                        </div>
                    </div>
                </div>

                <p class="text-[11px] text-brand-muted text-center mt-3">
                    Pratinjau tampilan di atas diperbarui secara langsung mengikuti form.
                </p>
            </div>
        </div>

        <!-- Kolom Form Pengaturan -->
        <div class="lg:col-span-8 space-y-6">
            <!-- Banner Promosi Beranda (Dinamis Multi-Banner) -->
            <div class="bg-white rounded-2xl border border-brand-border p-6 shadow-xs space-y-4">
                <div class="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-3 pb-3 border-b border-brand-border">
                    <div class="flex items-center gap-2.5">
                        <div class="w-8 h-8 rounded-xl bg-brand-surfaceLow text-brand-primary border border-brand-border flex items-center justify-center font-bold text-xs shrink-0">
                            <i data-lucide="layout-template" class="w-4 h-4"></i>
                        </div>
                        <div>
                            <h3 class="font-bold text-brand-text text-sm">Banner Promosi Beranda</h3>
                            <p class="text-[11px] text-brand-muted">Kelola slide banner dinamis yang tampil di bagian atas beranda Ketok App.</p>
                        </div>
                    </div>
                    <button type="button"
                            @click="openAddBanner('ketok_app')"
                            class="px-3.5 py-2 rounded-xl bg-brand-primary text-white text-xs font-bold hover:bg-black transition-colors inline-flex items-center justify-center gap-1.5 cursor-pointer shrink-0">
                        <i data-lucide="plus" class="w-3.5 h-3.5"></i>
                        <span>Tambah Banner</span>
                    </button>
                </div>

                @if($ketokAppBanners->isEmpty())
                    <div class="rounded-xl border border-dashed border-brand-border bg-gray-50 p-6 text-center space-y-2">
                        <i data-lucide="images" class="w-8 h-8 mx-auto text-gray-400"></i>
                        <p class="text-xs font-semibold text-brand-text">Belum ada banner kustom tersimpan</p>
                        <p class="text-[11px] text-brand-muted max-w-md mx-auto">
                            Saat kosong, beranda Ketok App menampilkan 3 banner promo default. Tambahkan banner di sini agar beranda menampilkan banner Anda secara real-time.
                        </p>
                    </div>
                @else
                    <div class="space-y-3">
                        @foreach($ketokAppBanners as $banner)
                            <div class="p-3 rounded-xl border border-brand-border bg-gray-50/70 flex flex-col sm:flex-row sm:items-center gap-3.5">
                                <div class="w-full sm:w-40 aspect-[16/7] rounded-lg overflow-hidden border border-brand-border bg-gray-200 shrink-0">
                                    <img src="{{ $banner->gambar_url }}" alt="{{ $banner->judul ?: 'Banner' }}" class="w-full h-full object-cover">
                                </div>

                                <div class="flex-1 min-w-0 space-y-1">
                                    <div class="flex flex-wrap items-center gap-1.5">
                                        <span class="px-2 py-0.5 rounded-md bg-white border border-brand-border text-[10px] font-bold text-brand-text">
                                            Urutan #{{ $banner->urutan }}
                                        </span>
                                        <span class="px-2 py-0.5 rounded-full text-[10px] font-bold {{ $banner->aktif ? 'bg-emerald-50 text-emerald-700 border border-emerald-200' : 'bg-gray-100 text-gray-600 border border-gray-200' }}">
                                            {{ $banner->aktif ? 'Aktif' : 'Nonaktif' }}
                                        </span>
                                        <span class="px-2 py-0.5 rounded-full bg-sky-50 text-sky-700 border border-sky-200 text-[10px] font-semibold">
                                            Ketuk: {{ $tautanLabels[$banner->tautan_tujuan] ?? 'Cari Jasa' }}
                                        </span>
                                    </div>
                                    <p class="text-xs font-bold text-brand-text truncate">
                                        {{ $banner->judul ?: 'Banner Promosi #' . $loop->iteration }}
                                    </p>
                                    @if(!str_starts_with($banner->gambar_url, 'data:'))
                                        <p class="text-[10px] text-brand-muted truncate">{{ $banner->gambar_url }}</p>
                                    @else
                                        <p class="text-[10px] text-brand-muted">Gambar unggahan lokal (tersimpan di database)</p>
                                    @endif
                                </div>

                                <div class="flex items-center gap-1.5 shrink-0">
                                    <form action="{{ route('admin.tampilan_aplikasi.banners.toggle', $banner->id_banner) }}" method="POST">
                                        @csrf
                                        <button type="submit"
                                                title="{{ $banner->aktif ? 'Nonaktifkan' : 'Aktifkan' }}"
                                                class="px-2.5 py-1.5 rounded-lg border border-brand-border bg-white text-[11px] font-semibold text-brand-text hover:bg-gray-100 transition-colors cursor-pointer">
                                            {{ $banner->aktif ? 'Nonaktifkan' : 'Aktifkan' }}
                                        </button>
                                    </form>

                                    <button type="button"
                                            @click="openEditBanner({{ $banner->id_banner }})"
                                            class="px-2.5 py-1.5 rounded-lg border border-brand-border bg-white text-[11px] font-semibold text-brand-text hover:bg-gray-100 transition-colors cursor-pointer">
                                        Edit
                                    </button>

                                    <form action="{{ route('admin.tampilan_aplikasi.banners.destroy', $banner->id_banner) }}"
                                          method="POST"
                                          data-confirm-title="Hapus Banner"
                                          data-confirm-message="Yakin ingin menghapus banner ini? Banner tidak akan lagi tampil di beranda Ketok App."
                                          data-confirm-type="danger">
                                        @csrf
                                        @method('DELETE')
                                        <button type="submit"
                                                class="px-2.5 py-1.5 rounded-lg border border-rose-200 bg-rose-50 text-[11px] font-semibold text-rose-700 hover:bg-rose-100 transition-colors cursor-pointer">
                                            Hapus
                                        </button>
                                    </form>
                                </div>
                            </div>
                        @endforeach
                    </div>
                @endif
            </div>

            <form action="{{ route('admin.tampilan_aplikasi.update', 'ketok_app') }}" method="POST" enctype="multipart/form-data" class="space-y-6">
                @csrf

                <!-- 1. Identitas Brand & Logo -->
                <div class="bg-white rounded-2xl border border-brand-border p-6 shadow-xs space-y-4">
                    <div class="flex items-center gap-2.5 pb-3 border-b border-brand-border">
                        <div class="w-8 h-8 rounded-xl bg-brand-surfaceLow text-brand-primary border border-brand-border flex items-center justify-center font-bold text-xs">
                            <i data-lucide="image" class="w-4 h-4"></i>
                        </div>
                        <div>
                            <h3 class="font-bold text-brand-text text-sm">Logo & Identitas Ketok App</h3>
                            <p class="text-[11px] text-brand-muted">Atur nama aplikasi, tagline slogan, dan logo resmi</p>
                        </div>
                    </div>

                    <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
                        <div>
                            <label class="block text-xs font-semibold text-brand-text mb-1">Nama Aplikasi</label>
                            <input type="text" name="nama_aplikasi" x-model="appNama" value="{{ old('nama_aplikasi', $ketokAppConfig->nama_aplikasi) }}" required 
                                   class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                        </div>

                        <div>
                            <label class="block text-xs font-semibold text-brand-text mb-1">Tagline / Slogan</label>
                            <input type="text" name="tagline" x-model="appTagline" value="{{ old('tagline', $ketokAppConfig->tagline) }}" 
                                   placeholder="Cth: Solusi Cepat Tukang Pertukangan Rumah"
                                   class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                        </div>
                    </div>

                    <div>
                        <label class="block text-xs font-semibold text-brand-text mb-1">Unggah Berkas Logo Baru (PNG/JPG/WEBP/SVG)</label>
                        <input type="file" name="logo_file" @change="handleLogoChange($event, 'app')" accept="image/*"
                               class="w-full text-xs text-brand-text file:mr-4 file:py-2 file:px-4 file:rounded-xl file:border-0 file:text-xs file:font-semibold file:bg-brand-primary file:text-white hover:file:bg-black file:cursor-pointer border border-brand-border rounded-xl p-1 bg-white">
                        <p class="text-[11px] text-brand-muted mt-1">Rekomendasi rasio 1:1 (persegi), resolusi minimal 512x512 piksel.</p>
                    </div>

                    <div>
                        <label class="block text-xs font-semibold text-brand-text mb-1">Atau Gunakan URL Logo Langsung</label>
                        <input type="text" name="logo_url" x-model="appLogoPreview" value="{{ old('logo_url', $ketokAppConfig->logo_url) }}" placeholder="https://..."
                               class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                    </div>
                </div>

                <!-- 3. Kontak Bantuan Customer Service -->
                <div class="bg-white rounded-2xl border border-brand-border p-6 shadow-xs space-y-4">
                    <div class="flex items-center gap-2.5 pb-3 border-b border-brand-border">
                        <div class="w-8 h-8 rounded-xl bg-brand-surfaceLow text-brand-primary border border-brand-border flex items-center justify-center font-bold text-xs">
                            <i data-lucide="phone" class="w-4 h-4"></i>
                        </div>
                        <div>
                            <h3 class="font-bold text-brand-text text-sm">Kontak Bantuan & Layanan</h3>
                            <p class="text-[11px] text-brand-muted">Kontak yang dihubungi pelanggan saat menekan tombol bantuan</p>
                        </div>
                    </div>

                    <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
                        <div>
                            <label class="block text-xs font-semibold text-brand-text mb-1">Nomor WhatsApp Customer Service</label>
                            <input type="text" name="kontak_cs" x-model="appCs" value="{{ old('kontak_cs', $ketokAppConfig->kontak_cs) }}" placeholder="Cth: 081234567890"
                                   class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                        </div>

                        <div>
                            <label class="block text-xs font-semibold text-brand-text mb-1">Email Layanan Pelanggan</label>
                            <input type="email" name="email_bantuan" x-model="appEmail" value="{{ old('email_bantuan', $ketokAppConfig->email_bantuan) }}" placeholder="support@ketok.id"
                                   class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                        </div>
                    </div>
                </div>

                <!-- 4. Versi & Mode Maintenance -->
                <div class="bg-white rounded-2xl border border-brand-border p-6 shadow-xs space-y-4">
                    <div class="flex items-center gap-2.5 pb-3 border-b border-brand-border">
                        <div class="w-8 h-8 rounded-xl bg-brand-surfaceLow text-brand-primary border border-brand-border flex items-center justify-center font-bold text-xs">
                            <i data-lucide="shield-alert" class="w-4 h-4"></i>
                        </div>
                        <div>
                            <h3 class="font-bold text-brand-text text-sm">Versi Aplikasi & Status Pemeliharaan</h3>
                            <p class="text-[11px] text-brand-muted">Kontrol versi rilis dan mode maintenance darurat</p>
                        </div>
                    </div>

                    <div>
                        <label class="block text-xs font-semibold text-brand-text mb-1">Versi Aplikasi Terkini</label>
                        <input type="text" name="versi_aplikasi" x-model="appVersi" value="{{ old('versi_aplikasi', $ketokAppConfig->versi_aplikasi) }}" placeholder="1.0.0"
                               class="w-48 text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                    </div>

                    <div class="p-4 rounded-xl bg-gray-50 border border-brand-border space-y-3">
                        <div class="flex items-center justify-between">
                            <div>
                                <p class="text-xs font-bold text-brand-text">Mode Pemeliharaan (Maintenance)</p>
                                <p class="text-[11px] text-brand-muted">Jika diaktifkan, pengguna aplikasi Ketok App akan melihat layar pemeliharaan sistem.</p>
                            </div>
                            <label class="relative inline-flex items-center cursor-pointer">
                                <input type="checkbox" name="status_maintenance" value="1" x-model="appMaintenance" class="sr-only peer">
                                <div class="w-11 h-6 bg-gray-200 peer-focus:outline-none rounded-full peer peer-checked:after:translate-x-full peer-checked:after:border-white after:content-[''] after:absolute after:top-[2px] after:left-[2px] after:bg-white after:border-gray-300 after:border after:rounded-full after:h-5 after:w-5 after:transition-all peer-checked:bg-rose-600"></div>
                            </label>
                        </div>

                        <div x-show="appMaintenance" class="pt-2 border-t border-brand-border">
                            <label class="block text-xs font-semibold text-brand-text mb-1">Pesan Pemeliharaan untuk Pengguna</label>
                            <textarea name="pesan_maintenance" rows="2" placeholder="Kami sedang meningkatkan layanan untuk pengalaman terbaik Anda..."
                                      class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">{{ old('pesan_maintenance', $ketokAppConfig->pesan_maintenance) }}</textarea>
                        </div>
                    </div>
                </div>

                <div class="flex justify-end">
                    <button type="submit" class="px-6 py-3 rounded-xl bg-brand-primary text-white font-bold text-xs hover:bg-black transition-colors shadow-xs flex items-center gap-2 cursor-pointer">
                        <i data-lucide="check" class="w-4 h-4 text-white"></i>
                        <span>Simpan Pengaturan Ketok App</span>
                    </button>
                </div>
            </form>
        </div>
    </div>


    <!-- ========================================================================= -->
    <!-- TAB 2: KETOK MITRA (TUKANG) -->
    <!-- ========================================================================= -->
    <div x-show="activeTab === 'ketok_mitra'" x-cloak class="grid grid-cols-1 lg:grid-cols-12 gap-6">
        <!-- Kolom Pratinjau (Mockup) -->
        <div class="lg:col-span-4 space-y-4">
            <div class="bg-white rounded-2xl border border-brand-border p-5 shadow-xs sticky top-24">
                <div class="flex items-center justify-between pb-3 border-b border-brand-border">
                    <span class="text-xs font-bold text-brand-text uppercase tracking-wider flex items-center gap-1.5">
                        <i data-lucide="eye" class="w-3.5 h-3.5 text-brand-muted"></i>
                        Pratinjau Ketok Mitra
                    </span>
                    <span class="px-2 py-0.5 rounded-full text-[10px] font-bold"
                          :class="mitraMaintenance ? 'bg-rose-50 text-rose-700 border border-rose-200' : 'bg-emerald-50 text-emerald-700 border border-emerald-200'"
                          x-text="mitraMaintenance ? 'Maintenance' : 'Aktif'"></span>
                </div>

                <!-- Phone Screen Simulation -->
                <div class="mt-4 rounded-2xl border-2 border-brand-border bg-gray-50 p-4 shadow-inner space-y-4">
                    <!-- App Bar / Brand Header -->
                    <div class="bg-brand-primary text-white rounded-xl p-3 border border-white/10 shadow-xs flex items-center gap-3">
                        <div class="w-12 h-12 rounded-xl bg-black border border-white/20 overflow-hidden flex items-center justify-center shrink-0 p-1">
                            <img :src="mitraLogoPreview" alt="Logo Mitra" class="w-full h-full object-contain">
                        </div>
                        <div class="min-w-0">
                            <p class="font-extrabold text-sm text-white truncate" x-text="mitraNama || 'Ketok Mitra'"></p>
                            <p class="text-[10px] text-gray-300 truncate" x-text="mitraTagline || 'Aplikasi Mitra Tukang Profesional'"></p>
                        </div>
                    </div>

                    <!-- Banner Info Mitra Preview -->
                    <div>
                        <p class="text-[10px] font-bold text-brand-muted uppercase mb-1">Banner Pengumuman Mitra</p>
                        <div class="rounded-xl overflow-hidden border border-brand-border bg-gray-200 aspect-16/9 flex items-center justify-center relative">
                            <template x-if="mitraBannerPreview">
                                <img :src="mitraBannerPreview" alt="Banner Mitra" class="w-full h-full object-cover">
                            </template>
                            <template x-if="!mitraBannerPreview">
                                <div class="text-center p-3 text-gray-400">
                                    <i data-lucide="image" class="w-6 h-6 mx-auto mb-1 opacity-50"></i>
                                    <span class="text-[10px]">Belum ada banner pengumuman</span>
                                </div>
                            </template>
                        </div>
                    </div>

                    <!-- Kontak & Info -->
                    <div class="p-3 bg-white rounded-xl border border-brand-border space-y-1.5 text-[11px]">
                        <div class="flex items-center justify-between text-brand-muted">
                            <span>CS Mitra (WhatsApp):</span>
                            <span class="font-bold text-brand-text font-mono" x-text="mitraCs || '-'"></span>
                        </div>
                        <div class="flex items-center justify-between text-brand-muted">
                            <span>Email Khusus Mitra:</span>
                            <span class="font-medium text-brand-text truncate ml-2" x-text="mitraEmail || '-'"></span>
                        </div>
                        <div class="flex items-center justify-between text-brand-muted pt-1 border-t border-brand-border">
                            <span>Versi Rilis:</span>
                            <span class="font-mono text-brand-text font-bold" x-text="'v' + (mitraVersi || '1.0.0')"></span>
                        </div>
                    </div>
                </div>

                <p class="text-[11px] text-brand-muted text-center mt-3">
                    Pratinjau tampilan di atas diperbarui secara langsung mengikuti form.
                </p>
            </div>
        </div>

        <!-- Kolom Form Pengaturan -->
        <div class="lg:col-span-8">
            <form action="{{ route('admin.tampilan_aplikasi.update', 'ketok_mitra') }}" method="POST" enctype="multipart/form-data" class="space-y-6">
                @csrf

                <!-- 1. Identitas Brand & Logo -->
                <div class="bg-white rounded-2xl border border-brand-border p-6 shadow-xs space-y-4">
                    <div class="flex items-center gap-2.5 pb-3 border-b border-brand-border">
                        <div class="w-8 h-8 rounded-xl bg-brand-surfaceLow text-brand-primary border border-brand-border flex items-center justify-center font-bold text-xs">
                            <i data-lucide="hard-hat" class="w-4 h-4"></i>
                        </div>
                        <div>
                            <h3 class="font-bold text-brand-text text-sm">Logo & Identitas Ketok Mitra</h3>
                            <p class="text-[11px] text-brand-muted">Atur nama aplikasi, tagline, dan logo khusus aplikasi mitra tukang</p>
                        </div>
                    </div>

                    <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
                        <div>
                            <label class="block text-xs font-semibold text-brand-text mb-1">Nama Aplikasi</label>
                            <input type="text" name="nama_aplikasi" x-model="mitraNama" value="{{ old('nama_aplikasi', $ketokMitraConfig->nama_aplikasi) }}" required 
                                   class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                        </div>

                        <div>
                            <label class="block text-xs font-semibold text-brand-text mb-1">Tagline / Slogan Mitra</label>
                            <input type="text" name="tagline" x-model="mitraTagline" value="{{ old('tagline', $ketokMitraConfig->tagline) }}" 
                                   placeholder="Cth: Aplikasi Khusus Tukang & Mitra Profesional"
                                   class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                        </div>
                    </div>

                    <div>
                        <label class="block text-xs font-semibold text-brand-text mb-1">Unggah Berkas Logo Mitra Baru (PNG/JPG/WEBP/SVG)</label>
                        <input type="file" name="logo_file" @change="handleLogoChange($event, 'mitra')" accept="image/*"
                               class="w-full text-xs text-brand-text file:mr-4 file:py-2 file:px-4 file:rounded-xl file:border-0 file:text-xs file:font-semibold file:bg-brand-primary file:text-white hover:file:bg-black file:cursor-pointer border border-brand-border rounded-xl p-1 bg-white">
                        <p class="text-[11px] text-brand-muted mt-1">Rekomendasi rasio 1:1 (persegi), resolusi minimal 512x512 piksel.</p>
                    </div>

                    <div>
                        <label class="block text-xs font-semibold text-brand-text mb-1">Atau Gunakan URL Logo Langsung</label>
                        <input type="text" name="logo_url" x-model="mitraLogoPreview" value="{{ old('logo_url', $ketokMitraConfig->logo_url) }}" placeholder="https://..."
                               class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                    </div>
                </div>

                <!-- 2. Banner Pengumuman Mitra -->
                <div class="bg-white rounded-2xl border border-brand-border p-6 shadow-xs space-y-4">
                    <div class="flex items-center gap-2.5 pb-3 border-b border-brand-border">
                        <div class="w-8 h-8 rounded-xl bg-brand-surfaceLow text-brand-primary border border-brand-border flex items-center justify-center font-bold text-xs">
                            <i data-lucide="megaphone" class="w-4 h-4"></i>
                        </div>
                        <div>
                            <h3 class="font-bold text-brand-text text-sm">Banner Pengumuman / Edukasi Mitra</h3>
                            <p class="text-[11px] text-brand-muted">Banner pengumuman penting atau edukasi yang tampil di aplikasi mitra</p>
                        </div>
                    </div>

                    <div>
                        <label class="block text-xs font-semibold text-brand-text mb-1">Unggah Berkas Banner Baru</label>
                        <input type="file" name="banner_file" @change="handleBannerChange($event, 'mitra')" accept="image/*"
                               class="w-full text-xs text-brand-text file:mr-4 file:py-2 file:px-4 file:rounded-xl file:border-0 file:text-xs file:font-semibold file:bg-brand-primary file:text-white hover:file:bg-black file:cursor-pointer border border-brand-border rounded-xl p-1 bg-white">
                        <p class="text-[11px] text-brand-muted mt-1">Rekomendasi rasio 16:9 landscape.</p>
                    </div>

                    <div>
                        <label class="block text-xs font-semibold text-brand-text mb-1">Atau Gunakan URL Banner</label>
                        <input type="text" name="banner_promo_url" x-model="mitraBannerPreview" value="{{ old('banner_promo_url', $ketokMitraConfig->banner_promo_url) }}" placeholder="https://..."
                               class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                    </div>
                </div>

                <!-- 3. Kontak Bantuan CS Mitra -->
                <div class="bg-white rounded-2xl border border-brand-border p-6 shadow-xs space-y-4">
                    <div class="flex items-center gap-2.5 pb-3 border-b border-brand-border">
                        <div class="w-8 h-8 rounded-xl bg-brand-surfaceLow text-brand-primary border border-brand-border flex items-center justify-center font-bold text-xs">
                            <i data-lucide="phone" class="w-4 h-4"></i>
                        </div>
                        <div>
                            <h3 class="font-bold text-brand-text text-sm">Kontak Bantuan & Support Mitra</h3>
                            <p class="text-[11px] text-brand-muted">Kontak CS khusus untuk mitra/tukang berkonsultasi seputar pesanan atau pencairan</p>
                        </div>
                    </div>

                    <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
                        <div>
                            <label class="block text-xs font-semibold text-brand-text mb-1">Nomor WhatsApp CS Mitra</label>
                            <input type="text" name="kontak_cs" x-model="mitraCs" value="{{ old('kontak_cs', $ketokMitraConfig->kontak_cs) }}" placeholder="Cth: 081234567891"
                                   class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                        </div>

                        <div>
                            <label class="block text-xs font-semibold text-brand-text mb-1">Email Support Mitra</label>
                            <input type="email" name="email_bantuan" x-model="mitraEmail" value="{{ old('email_bantuan', $ketokMitraConfig->email_bantuan) }}" placeholder="mitra@ketok.id"
                                   class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                        </div>
                    </div>
                </div>

                <!-- 4. Versi & Mode Maintenance -->
                <div class="bg-white rounded-2xl border border-brand-border p-6 shadow-xs space-y-4">
                    <div class="flex items-center gap-2.5 pb-3 border-b border-brand-border">
                        <div class="w-8 h-8 rounded-xl bg-brand-surfaceLow text-brand-primary border border-brand-border flex items-center justify-center font-bold text-xs">
                            <i data-lucide="shield-alert" class="w-4 h-4"></i>
                        </div>
                        <div>
                            <h3 class="font-bold text-brand-text text-sm">Versi Aplikasi & Status Pemeliharaan</h3>
                            <p class="text-[11px] text-brand-muted">Kontrol versi rilis dan mode maintenance aplikasi mitra</p>
                        </div>
                    </div>

                    <div>
                        <label class="block text-xs font-semibold text-brand-text mb-1">Versi Aplikasi Terkini</label>
                        <input type="text" name="versi_aplikasi" x-model="mitraVersi" value="{{ old('versi_aplikasi', $ketokMitraConfig->versi_aplikasi) }}" placeholder="1.0.0"
                               class="w-48 text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                    </div>

                    <div class="p-4 rounded-xl bg-gray-50 border border-brand-border space-y-3">
                        <div class="flex items-center justify-between">
                            <div>
                                <p class="text-xs font-bold text-brand-text">Mode Pemeliharaan (Maintenance)</p>
                                <p class="text-[11px] text-brand-muted">Jika diaktifkan, mitra akan melihat layar pemeliharaan sistem.</p>
                            </div>
                            <label class="relative inline-flex items-center cursor-pointer">
                                <input type="checkbox" name="status_maintenance" value="1" x-model="mitraMaintenance" class="sr-only peer">
                                <div class="w-11 h-6 bg-gray-200 peer-focus:outline-none rounded-full peer peer-checked:after:translate-x-full peer-checked:after:border-white after:content-[''] after:absolute after:top-[2px] after:left-[2px] after:bg-white after:border-gray-300 after:border after:rounded-full after:h-5 after:w-5 after:transition-all peer-checked:bg-rose-600"></div>
                            </label>
                        </div>

                        <div x-show="mitraMaintenance" class="pt-2 border-t border-brand-border">
                            <label class="block text-xs font-semibold text-brand-text mb-1">Pesan Pemeliharaan untuk Mitra</label>
                            <textarea name="pesan_maintenance" rows="2" placeholder="Sistem kemitraan sedang dalam pemeliharaan berkala..."
                                      class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">{{ old('pesan_maintenance', $ketokMitraConfig->pesan_maintenance) }}</textarea>
                        </div>
                    </div>
                </div>

                <div class="flex justify-end">
                    <button type="submit" class="px-6 py-3 rounded-xl bg-brand-primary text-white font-bold text-xs hover:bg-black transition-colors shadow-xs flex items-center gap-2 cursor-pointer">
                        <i data-lucide="check" class="w-4 h-4 text-white"></i>
                        <span>Simpan Pengaturan Ketok Mitra</span>
                    </button>
                </div>
            </form>
        </div>
    </div>

    <!-- Modal Tambah / Edit Banner -->
    <div x-show="bannerModalOpen"
         x-cloak
         class="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/50 backdrop-blur-xs">
        <div @click.away="bannerModalOpen = false"
             class="bg-white rounded-2xl border border-brand-border shadow-2xl w-full max-w-lg overflow-hidden">
            <div class="px-5 py-4 border-b border-brand-border flex items-center justify-between">
                <h3 class="text-sm font-bold text-brand-text" x-text="bannerModalMode === 'add' ? 'Tambah Banner Beranda' : 'Edit Banner Beranda'"></h3>
                <button type="button" @click="bannerModalOpen = false" class="p-1 rounded-lg text-brand-muted hover:text-brand-text cursor-pointer">
                    <i data-lucide="x" class="w-4 h-4"></i>
                </button>
            </div>

            <form :action="bannerFormAction" method="POST" enctype="multipart/form-data" class="p-5 space-y-4">
                @csrf
                <template x-if="bannerModalMode === 'edit'">
                    <input type="hidden" name="_method" value="PUT">
                </template>
                <input type="hidden" name="gambar_data_uri" x-model="bannerDataUri">

                <!-- Preview -->
                <div>
                    <label class="block text-xs font-semibold text-brand-text mb-1.5">Pratinjau Banner (Rasio 16:7)</label>
                    <div class="rounded-xl overflow-hidden border border-brand-border bg-gray-100 aspect-[16/7] flex items-center justify-center relative">
                        <template x-if="bannerPreview">
                            <img :src="bannerPreview" alt="Preview Banner" class="w-full h-full object-cover">
                        </template>
                        <div x-show="!bannerPreview" class="text-center text-gray-400 p-4">
                            <i data-lucide="image" class="w-6 h-6 mx-auto mb-1 opacity-50"></i>
                            <span class="text-[11px] block">Unggah gambar atau masukkan URL untuk melihat pratinjau</span>
                        </div>
                    </div>
                </div>

                <div>
                    <label class="block text-xs font-semibold text-brand-text mb-1">Unggah Gambar Banner (JPG/PNG/WEBP)</label>
                    <input type="file"
                           x-ref="bannerFileInput"
                           name="banner_file"
                           @change="handleModalBannerFile($event)"
                           accept="image/png,image/jpeg,image/webp"
                           class="w-full text-xs text-brand-text file:mr-4 file:py-2 file:px-4 file:rounded-xl file:border-0 file:text-xs file:font-semibold file:bg-brand-primary file:text-white hover:file:bg-black file:cursor-pointer border border-brand-border rounded-xl p-1 bg-white">
                    <p class="text-[11px] text-brand-muted mt-1">Gambar otomatis dioptimalkan ke lebar maksimal 1280px agar ringan di aplikasi.</p>
                </div>

                <div>
                    <label class="block text-xs font-semibold text-brand-text mb-1">Atau Masukkan URL Gambar (Opsional)</label>
                    <input type="text"
                           name="gambar_url"
                           x-model="bannerUrlInput"
                           @input="if (bannerUrlInput.trim()) { bannerPreview = bannerUrlInput.trim(); bannerDataUri = ''; }"
                           placeholder="https://..."
                           class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                </div>

                <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                    <div>
                        <label class="block text-xs font-semibold text-brand-text mb-1">Judul / Label Banner</label>
                        <input type="text"
                               name="judul"
                               x-model="bannerJudul"
                               placeholder="Cth: Promo Servis AC Akhir Tahun"
                               class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                    </div>

                    <div>
                        <label class="block text-xs font-semibold text-brand-text mb-1">Aksi Saat Diketuk</label>
                        <select name="tautan_tujuan"
                                x-model="bannerTautan"
                                class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                            <option value="cari_jasa">Buka Cari Jasa</option>
                            <option value="jasa_populer">Buka Jasa Populer</option>
                            <option value="semua_kategori">Buka Semua Kategori</option>
                            <option value="tips_artikel">Buka Tips & Artikel</option>
                            <option value="none">Tidak Ada Aksi</option>
                        </select>
                    </div>
                </div>

                <div class="grid grid-cols-1 sm:grid-cols-2 gap-3 items-center">
                    <div>
                        <label class="block text-xs font-semibold text-brand-text mb-1">Urutan Tampil</label>
                        <input type="number"
                               name="urutan"
                               x-model="bannerUrutan"
                               min="0"
                               max="999"
                               class="w-full text-xs rounded-xl border border-brand-border px-3.5 py-2.5 bg-white focus:ring-2 focus:ring-brand-dark focus:outline-none">
                    </div>

                    <div class="pt-4">
                        <input type="hidden" name="aktif" value="0">
                        <label class="inline-flex items-center gap-2 cursor-pointer">
                            <input type="checkbox" name="aktif" value="1" x-model="bannerAktif" class="rounded border-brand-border text-brand-primary focus:ring-brand-dark">
                            <span class="text-xs font-semibold text-brand-text">Tampilkan (Aktif)</span>
                        </label>
                    </div>
                </div>

                <div class="flex items-center justify-end gap-2 pt-3 border-t border-brand-border">
                    <button type="button"
                            @click="bannerModalOpen = false"
                            class="px-4 py-2 rounded-xl border border-brand-border text-xs font-semibold text-brand-text hover:bg-gray-50 cursor-pointer">
                        Batal
                    </button>
                    <button type="submit"
                            :disabled="bannerCompressing"
                            class="px-5 py-2 rounded-xl bg-brand-primary text-white text-xs font-bold hover:bg-black transition-colors disabled:opacity-50 cursor-pointer">
                        <span x-text="bannerCompressing ? 'Memproses gambar...' : (bannerModalMode === 'add' ? 'Simpan Banner' : 'Perbarui Banner')"></span>
                    </button>
                </div>
            </form>
        </div>
    </div>

</div>
@endsection
