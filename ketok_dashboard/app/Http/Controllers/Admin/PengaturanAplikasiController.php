<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\BannerAplikasi;
use App\Models\PengaturanAplikasi;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Http;

class PengaturanAplikasiController extends Controller
{
    public function index()
    {
        $ketokAppConfig = PengaturanAplikasi::getByTipe('ketok_app');
        $ketokMitraConfig = PengaturanAplikasi::getByTipe('ketok_mitra');

        $ketokAppBanners = BannerAplikasi::where('tipe_app', 'ketok_app')
            ->orderBy('urutan')
            ->orderBy('id_banner')
            ->get();

        $ketokMitraBanners = BannerAplikasi::where('tipe_app', 'ketok_mitra')
            ->orderBy('urutan')
            ->orderBy('id_banner')
            ->get();

        return view('admin.pengaturan_aplikasi.index', compact(
            'ketokAppConfig',
            'ketokMitraConfig',
            'ketokAppBanners',
            'ketokMitraBanners'
        ));
    }

    public function update(Request $request, $tipe)
    {
        if (!in_array($tipe, ['ketok_app', 'ketok_mitra'])) {
            abort(404);
        }

        $request->validate([
            'nama_aplikasi' => 'required|string|max:100',
            'tagline' => 'nullable|string|max:255',
            'logo_file' => 'nullable|image|mimes:jpeg,png,jpg,webp,svg|max:2048',
            'logo_url' => 'nullable|string|max:500',
            'banner_file' => 'nullable|image|mimes:jpeg,png,jpg,webp,svg|max:4096',
            'banner_promo_url' => 'nullable|string|max:500',
            'kontak_cs' => 'nullable|string|max:50',
            'email_bantuan' => 'nullable|email|max:100',
            'versi_aplikasi' => 'nullable|string|max:20',
            'status_maintenance' => 'nullable|boolean',
            'pesan_maintenance' => 'nullable|string',
        ]);

        $config = PengaturanAplikasi::getByTipe($tipe);

        $uploadDir = public_path('uploads/branding');
        if (!File::exists($uploadDir)) {
            File::makeDirectory($uploadDir, 0755, true);
        }

        $logoUrl = $request->logo_url ?: $config->logo_url;
        if ($request->hasFile('logo_file')) {
            $file = $request->file('logo_file');
            $fileName = "logo_{$tipe}_" . time() . '.' . $file->getClientOriginalExtension();
            $file->move($uploadDir, $fileName);
            $logoUrl = asset('uploads/branding/' . $fileName);
        }

        $bannerUrl = $request->banner_promo_url ?: $config->banner_promo_url;
        if ($request->hasFile('banner_file')) {
            $file = $request->file('banner_file');
            $fileName = "banner_{$tipe}_" . time() . '.' . $file->getClientOriginalExtension();
            $file->move($uploadDir, $fileName);
            $bannerUrl = asset('uploads/branding/' . $fileName);
        }

        $config->update([
            'nama_aplikasi' => trim($request->nama_aplikasi),
            'tagline' => $request->tagline ? trim($request->tagline) : null,
            'logo_url' => $logoUrl,
            'banner_promo_url' => $bannerUrl,
            'kontak_cs' => $request->kontak_cs ? trim($request->kontak_cs) : null,
            'email_bantuan' => $request->email_bantuan ? trim($request->email_bantuan) : null,
            'versi_aplikasi' => $request->versi_aplikasi ? trim($request->versi_aplikasi) : '1.0.0',
            'status_maintenance' => $request->has('status_maintenance') ? (bool)$request->status_maintenance : false,
            'pesan_maintenance' => $request->pesan_maintenance ? trim($request->pesan_maintenance) : null,
            'diperbarui_pada' => now(),
        ]);

        $appLabel = $tipe === 'ketok_app' ? 'Ketok App' : 'Ketok Mitra';
        return back()->with('success', "Pengaturan tampilan {$appLabel} berhasil disimpan.")
                     ->with('active_tab', $tipe);
    }

    public function storeBanner(Request $request, $tipe)
    {
        if (!in_array($tipe, ['ketok_app', 'ketok_mitra'])) {
            abort(404);
        }

        $request->validate([
            'judul' => 'nullable|string|max:120',
            'subjudul' => 'nullable|string|max:255',
            'tautan_tujuan' => 'nullable|in:cari_jasa,jasa_populer,semua_kategori,tips_artikel,none',
            'urutan' => 'nullable|integer|min:0|max:999',
            'aktif' => 'nullable|boolean',
            'banner_file' => 'nullable|image|mimes:jpeg,png,jpg,webp|max:5120',
            'gambar_url' => 'nullable|string|max:2500000',
            'gambar_data_uri' => 'nullable|string|max:2500000',
        ]);

        $gambarUrl = $this->resolveBannerImage($request, $tipe);
        if (!$gambarUrl) {
            return back()
                ->withErrors(['banner' => 'Silakan unggah gambar banner atau masukkan URL gambar yang valid.'])
                ->with('active_tab', $tipe);
        }

        $urutan = $request->filled('urutan')
            ? (int) $request->urutan
            : ((int) (BannerAplikasi::where('tipe_app', $tipe)->max('urutan') ?? 0) + 1);

        BannerAplikasi::create([
            'tipe_app' => $tipe,
            'judul' => $request->filled('judul') ? trim($request->judul) : null,
            'subjudul' => $request->filled('subjudul') ? trim($request->subjudul) : null,
            'gambar_url' => $gambarUrl,
            'tautan_tujuan' => $request->input('tautan_tujuan', 'cari_jasa'),
            'urutan' => $urutan,
            'aktif' => $request->boolean('aktif', true),
            'dibuat_pada' => now(),
            'diperbarui_pada' => now(),
        ]);

        $this->syncPrimaryBannerConfig($tipe);

        return back()
            ->with('success', 'Banner berhasil ditambahkan.')
            ->with('active_tab', $tipe);
    }

    public function updateBanner(Request $request, $id)
    {
        $banner = BannerAplikasi::findOrFail($id);

        $request->validate([
            'judul' => 'nullable|string|max:120',
            'subjudul' => 'nullable|string|max:255',
            'tautan_tujuan' => 'nullable|in:cari_jasa,jasa_populer,semua_kategori,tips_artikel,none',
            'urutan' => 'nullable|integer|min:0|max:999',
            'aktif' => 'nullable|boolean',
            'banner_file' => 'nullable|image|mimes:jpeg,png,jpg,webp|max:5120',
            'gambar_url' => 'nullable|string|max:2500000',
            'gambar_data_uri' => 'nullable|string|max:2500000',
        ]);

        $gambarUrl = $this->resolveBannerImage($request, $banner->tipe_app, $banner->gambar_url);

        $banner->update([
            'judul' => $request->filled('judul') ? trim($request->judul) : null,
            'subjudul' => $request->filled('subjudul') ? trim($request->subjudul) : null,
            'gambar_url' => $gambarUrl,
            'tautan_tujuan' => $request->input('tautan_tujuan', $banner->tautan_tujuan ?: 'cari_jasa'),
            'urutan' => $request->filled('urutan') ? (int) $request->urutan : $banner->urutan,
            'aktif' => $request->has('aktif') ? $request->boolean('aktif') : $banner->aktif,
            'diperbarui_pada' => now(),
        ]);

        $this->syncPrimaryBannerConfig($banner->tipe_app);

        return back()
            ->with('success', 'Banner berhasil diperbarui.')
            ->with('active_tab', $banner->tipe_app);
    }

    public function toggleBanner($id)
    {
        $banner = BannerAplikasi::findOrFail($id);
        $banner->update([
            'aktif' => !$banner->aktif,
            'diperbarui_pada' => now(),
        ]);

        $this->syncPrimaryBannerConfig($banner->tipe_app);

        $statusLabel = $banner->aktif ? 'diaktifkan' : 'dinonaktifkan';
        return back()
            ->with('success', "Banner berhasil {$statusLabel}.")
            ->with('active_tab', $banner->tipe_app);
    }

    public function destroyBanner($id)
    {
        $banner = BannerAplikasi::findOrFail($id);
        $tipe = $banner->tipe_app;
        $banner->delete();

        $this->syncPrimaryBannerConfig($tipe);

        return back()
            ->with('success', 'Banner berhasil dihapus.')
            ->with('active_tab', $tipe);
    }

    private function resolveBannerImage(Request $request, string $tipe, ?string $fallbackUrl = null): ?string
    {
        $dataUri = trim((string) $request->input('gambar_data_uri', ''));
        $rawUrl = trim((string) $request->input('gambar_url', ''));

        if ($request->hasFile('banner_file')) {
            $file = $request->file('banner_file');

            // Upload ke Supabase Storage jika kredensial tersedia di .env
            $supabaseUrl = rtrim((string) env('SUPABASE_URL', ''), '/');
            $supabaseKey = (string) (env('SUPABASE_SERVICE_ROLE_KEY') ?: env('SUPABASE_KEY') ?: '');
            if ($supabaseUrl !== '' && $supabaseKey !== '') {
                try {
                    $ext = $file->getClientOriginalExtension() ?: 'jpg';
                    $objectPath = "banners/{$tipe}_" . time() . '_' . bin2hex(random_bytes(4)) . ".{$ext}";
                    $response = Http::withHeaders([
                        'Authorization' => "Bearer {$supabaseKey}",
                        'apikey' => $supabaseKey,
                        'Content-Type' => $file->getMimeType() ?: 'image/jpeg',
                        'x-upsert' => 'true',
                    ])->withBody(file_get_contents($file->getRealPath()), $file->getMimeType() ?: 'image/jpeg')
                      ->post("{$supabaseUrl}/storage/v1/object/{$objectPath}");

                    if ($response->successful()) {
                        return "{$supabaseUrl}/storage/v1/object/public/{$objectPath}";
                    }
                } catch (\Throwable $e) {
                    // Fallback ke data URI agar tetap tampil di aplikasi mobile meskipun dashboard berjalan lokal
                }
            }

            if ($dataUri !== '' && str_starts_with($dataUri, 'data:image/')) {
                return $dataUri;
            }

            $mime = $file->getMimeType() ?: 'image/jpeg';
            $bytes = file_get_contents($file->getRealPath());
            if ($bytes !== false) {
                return 'data:' . $mime . ';base64,' . base64_encode($bytes);
            }
        }

        if ($dataUri !== '' && str_starts_with($dataUri, 'data:image/')) {
            return $dataUri;
        }

        if ($rawUrl !== '') {
            if (str_starts_with($rawUrl, 'http://') || str_starts_with($rawUrl, 'https://') || str_starts_with($rawUrl, 'data:image/')) {
                return $rawUrl;
            }
        }

        return $fallbackUrl;
    }

    private function syncPrimaryBannerConfig(string $tipe): void
    {
        $firstActive = BannerAplikasi::where('tipe_app', $tipe)
            ->where('aktif', true)
            ->orderBy('urutan')
            ->orderBy('id_banner')
            ->first();

        $config = PengaturanAplikasi::getByTipe($tipe);
        $config->update([
            'banner_promo_url' => $firstActive?->gambar_url,
            'diperbarui_pada' => now(),
        ]);
    }

    /**
     * Endpoint API publik untuk konsumsi aplikasi Flutter
     */
    public function getConfigApi($tipe)
    {
        if (!in_array($tipe, ['ketok_app', 'ketok_mitra'])) {
            return response()->json([
                'status' => 'error',
                'message' => 'Tipe aplikasi tidak valid.'
            ], 404);
        }

        $config = PengaturanAplikasi::getByTipe($tipe);
        $banners = BannerAplikasi::where('tipe_app', $tipe)
            ->where('aktif', true)
            ->orderBy('urutan')
            ->orderBy('id_banner')
            ->get();

        return response()->json([
            'status' => 'success',
            'data' => [
                'tipe_app' => $config->tipe_app,
                'nama_aplikasi' => $config->nama_aplikasi,
                'tagline' => $config->tagline,
                'logo_url' => $config->logo_url ? url($config->logo_url) : null,
                'banner_promo_url' => $config->banner_promo_url ? url($config->banner_promo_url) : null,
                'banners' => $banners,
                'kontak_cs' => $config->kontak_cs,
                'email_bantuan' => $config->email_bantuan,
                'versi_aplikasi' => $config->versi_aplikasi,
                'status_maintenance' => (bool)$config->status_maintenance,
                'pesan_maintenance' => $config->pesan_maintenance,
                'diperbarui_pada' => $config->diperbarui_pada,
            ]
        ]);
    }
}
