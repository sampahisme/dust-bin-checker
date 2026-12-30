import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/models.dart';
import '../services/location_service.dart';
import '../services/sync_service.dart';

class AssetRegistrationScreen extends StatefulWidget {
  final BinModel bin;

  const AssetRegistrationScreen({super.key, required this.bin});

  @override
  State<AssetRegistrationScreen> createState() =>
      _AssetRegistrationScreenState();
}

class _AssetRegistrationScreenState extends State<AssetRegistrationScreen> {
  final _colorCtrl = TextEditingController();
  final _capacityCtrl = TextEditingController();
  final _districtCtrl = TextEditingController();
  final _landmarkCtrl = TextEditingController();

  List<Map<String, dynamic>> _groups = [];
  String? _selectedGroupId;
  double? _lat;
  double? _lon;
  String? _photoPath;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  Future<void> _initData() async {
    final pos = await LocationService.getCurrentPosition();
    final rows = await Supabase.instance.client
        .from('groups')
        .select('id, group_name')
        .order('group_name');
    if (mounted) {
      setState(() {
        _lat = pos?.latitude;
        _lon = pos?.longitude;
        _groups = List<Map<String, dynamic>>.from(rows);
      });
    }
  }

  Future<void> _takePhoto() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.camera,
      imageQuality: 70,
      maxWidth: 1024,
    );
    if (file != null && mounted) {
      setState(() => _photoPath = file.path);
    }
  }

  Future<void> _saveAsset() async {
    if (_selectedGroupId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih kelompok rute terlebih dahulu.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final sb = Supabase.instance.client;
      String? photoUrl;
      if (_photoPath != null) {
        final path =
            'assets/${widget.bin.qrCode}_${DateTime.now().millisecondsSinceEpoch}.jpg';
        await sb.storage.from('bin-photos').upload(path, File(_photoPath!));
        photoUrl = sb.storage.from('bin-photos').getPublicUrl(path);
      }

      await sb.from('bins').update({
        'status': 'active',
        'group_id': _selectedGroupId,
        'latitude': _lat,
        'longitude': _lon,
        'color': _colorCtrl.text.trim(),
        'capacity': _capacityCtrl.text.trim(),
        'district': _districtCtrl.text.trim(),
        'landmark': _landmarkCtrl.text.trim(),
        'asset_photo_url': photoUrl,
        'registered_at': DateTime.now().toIso8601String(),
      }).eq('id', widget.bin.id);

      await SyncService.syncMasterBins();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${widget.bin.qrCode} berhasil didaftarkan.')),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal menyimpan aset: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _colorCtrl.dispose();
    _capacityCtrl.dispose();
    _districtCtrl.dispose();
    _landmarkCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Registrasi Aset: ${widget.bin.qrCode}')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Koordinat GPS: ${_lat != null ? "${_lat!.toStringAsFixed(6)}, ${_lon!.toStringAsFixed(6)}" : "Mengambil GPS..."}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _selectedGroupId,
              decoration: const InputDecoration(
                labelText: 'Kelompok / Rute',
                border: OutlineInputBorder(),
              ),
              items: _groups
                  .map((g) => DropdownMenuItem(
                        value: g['id'] as String,
                        child: Text(g['group_name'] as String),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _selectedGroupId = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _colorCtrl,
              decoration: const InputDecoration(
                labelText: 'Warna Bin',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _capacityCtrl,
              decoration: const InputDecoration(
                labelText: 'Kapasitas (mis. 120L / 240L)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _districtCtrl,
              decoration: const InputDecoration(
                labelText: 'Kelurahan / Ruas Jalan',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _landmarkCtrl,
              decoration: const InputDecoration(
                labelText: 'Patokan Lokasi',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _takePhoto,
              icon: const Icon(Icons.camera_alt),
              label: Text(_photoPath == null
                  ? 'Ambil Foto Fisik Awal'
                  : 'Foto Tersimpan (Ambil Ulang)'),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving ? null : _saveAsset,
              child: Text(_saving ? 'Menyimpan...' : 'Simpan & Aktifkan Bin'),
            ),
          ],
        ),
      ),
    );
  }
}
