<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class BannerAplikasi extends Model
{
    protected $table = 'banner_aplikasi';
    protected $primaryKey = 'id_banner';
    public $timestamps = false;

    protected $fillable = [
        'tipe_app',
        'judul',
        'subjudul',
        'gambar_url',
        'tautan_tujuan',
        'urutan',
        'aktif',
        'dibuat_pada',
        'diperbarui_pada',
    ];

    protected $casts = [
        'urutan' => 'integer',
        'aktif' => 'boolean',
    ];
}
