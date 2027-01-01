# Kubernetes lokal dan Google Cloud

Kedua aplikasi menggunakan manifest dasar yang sama. Kustomize memilih konfigurasi lokal atau GKE. Seluruh perintah berikut dijalankan dari folder utama `arus-transfer` setelah `git submodule update --init`. Cluster lokal memiliki saldo, riwayat, dan kredensial sendiri yang terpisah dari Docker Compose.

## Demo lokal tanpa akun cloud

Setelah instalasi, gunakan perintah berikut dari direktori proyek untuk memeriksa cluster dan membuka demo lokal.

```sh
./deploy/scripts/local.sh status
./deploy/scripts/local.sh demo
```

Terminal menampilkan kata sandi acak dan membuka dua port lokal selama proses berjalan. Buka [Arus](http://127.0.0.1:18081) sebagai `operator` dan [Waspada](http://127.0.0.1:18082) sebagai `analyst`. Kedua akun demo menggunakan kata sandi yang sama. Tekan Ctrl+C untuk menutup port. Jika pod tujuan diganti, jalankan ulang perintah demo.

### Instalasi baru dari Git

Unduh juga submodul Waspada dengan `git submodule update --init`. Siapkan Docker dengan BuildKit dan dukungan `docker image save --platform`, kubectl dengan Kustomize, kind, Bash, OpenSSL, dan Python 3. Versi uji menggunakan kind 0.33.0 dan kubectl 1.36.1. Binary dan kubeconfig dihasilkan atau dipasang secara lokal. Perintah berikut membuat cluster khusus jika belum ada, menjalankan pengujian Maven di Docker, memuat image, dan menunggu rollout.

```sh
./deploy/scripts/local.sh up
./deploy/scripts/local.sh test
./deploy/scripts/local.sh demo
```

Tes memakai saldo simulasi dan benar-benar memindahkan Rp5 juta dari rekening dengan saldo terbesar ke rekening dengan saldo terkecil. Hindari menjalankan transaksi lain bersamaan dengan tes. Bila frekuensi sudah melampaui ambang, tunggu 60 detik. Untuk memeriksa, memperbarui atau menghapus cluster:

```sh
kubectl --kubeconfig .runtime/kind.yaml -n banking get deploy,sts,po,pvc,svc,pdb
kubectl --kubeconfig .runtime/kind.yaml -n banking rollout history deployment/arus
./deploy/scripts/local.sh up
```

**Penghapusan permanen.** Jalankan `./deploy/scripts/local.sh delete` hanya saat data uji di cluster boleh hilang. Perintah menghapus cluster kind dan volume lokalnya. Docker Compose tetap terpisah. Jangan membagikan direktori `.runtime` karena menyimpan kubeconfig.

## Arsitektur

| Komponen | Pilihan dan konsekuensi |
| --- | --- |
| API Arus dan Waspada | Masing-masing dua replika lokal, rolling update dengan `maxUnavailable: 0`, probe startup, liveness, readiness dan PodDisruptionBudget. Proses berjalan non-root. |
| Pemeriksaan kesehatan | Readiness mencakup koneksi database dan, untuk Waspada, Redis. Liveness memeriksa proses aplikasi. Flyway mengulang koneksi saat database baru dinyalakan. |
| Database | Dua PostgreSQL dan satu Redis, masing-masing StatefulSet satu replika dan PVC 10 GiB. Redis menggunakan AOF. Volume mempertahankan data saat pod diganti. Tetap perlu backup terpisah untuk pemulihan bencana. |
| Akses | Aplikasi memakai ClusterIP, database memakai headless Service. NetworkPolicy membatasi koneksi masuk ke storage jika plugin jaringan mendukung penegakan kebijakan. Aplikasi diakses melalui port-forward. |
| Rahasia | Skrip membuat Secret dengan kata sandi acak saat instalasi pertama. Jika Secret hilang sedangkan PVC masih ada, pulihkan Secret lama sebelum menjalankan deployment lagi. |
| GKE | HPA mengatur 2–4 replika per aplikasi dengan target utilisasi CPU 70%. Scaling membutuhkan metrik cluster. Pengujian lokal hanya memvalidasi konfigurasi HPA. |

## Hasil pengujian

- Build Docker menjalankan 12 tes JUnit, seluruhnya lulus.
- Cluster kind satu node dengan Kubernetes 1.36.4 menjalankan tujuh pod Ready dan tiga PVC Bound.
- [Tes lintas pod](../tests/kubernetes.py) mengirim kasus melalui Arus, membaca dan menyetujui kasus melalui dua replika Waspada, lalu membagi delapan retry serentak ke dua replika Arus. Dua baris jurnal tercatat untuk satu transfer dan total saldo tetap Rp24.250.000.
- Setelah restart StatefulSet database Arus, kueri `select count(*), sum(delta) from entries` tetap menghasilkan dua baris dan total nol pada saat uji persistensi. Tes lintas pod berikutnya juga lulus.
- Validasi Terraform dan dua pengujian dengan mock provider lulus. Kubernetes API lokal menerima 17 objek dari overlay GKE melalui server-side dry run. Belum ada uji terhadap API GKE, IAM, registry, StorageClass Google atau beban cloud sesungguhnya.

## Google Cloud tanpa provisioning

[Konfigurasi Terraform](terraform/main.tf) menargetkan GKE Autopilot regional di Jakarta (`asia-southeast2`). Modul menyiapkan API, VPC khusus, subnet dan rentang alamat pod serta Service, service account node, Artifact Registry dan hak baca repositori untuk node. Desain mengikuti [contoh Terraform Autopilot dari Google Cloud](https://docs.cloud.google.com/kubernetes-engine/docs/how-to/creating-an-autopilot-cluster). Database tetap berada di Kubernetes.

Gunakan Terraform 1.9 hingga sebelum 2.0. Versi uji adalah 1.13.5. Validasi berikut tidak memerlukan login Google Cloud. Inisialisasi dapat mengunduh provider.

```sh
terraform -chdir=deploy/terraform init -backend=false -input=false
terraform -chdir=deploy/terraform fmt -check -recursive
terraform -chdir=deploy/terraform validate
terraform -chdir=deploy/terraform test
./deploy/scripts/gke.sh render
kubectl --kubeconfig .runtime/kind.yaml apply --dry-run=server -f .runtime/gke-release.yaml
```

Render memakai URL image contoh. Workflow [platform](../.github/workflows/platform.yml) mengulangi pengujian lokal di runner GitHub tanpa akses akun Google. Workflow memakai cluster sementara, tanpa provisioning di Google Cloud.

## Opsional untuk masa depan, deployment berbayar

**Bagian ini belum dijalankan.** Langkah berikut dapat menimbulkan biaya cluster, workload, disk, registry dan jaringan. Gunakan hanya sesudah menentukan anggaran, memperoleh izin dan memilih project sandbox khusus. Siapkan project dengan billing dan Service Usage API, hak untuk membuat resource Terraform dan IAM, mengunggah image serta mengelola cluster. Siapkan Google Cloud CLI, gke-gcloud-auth-plugin dan Docker Buildx untuk linux/amd64. Pastikan project tidak memiliki resource lain bernama sama.

```sh
export TF_VAR_project_id='ganti-dengan-id-project'
gcloud auth login
gcloud auth application-default login
terraform -chdir=deploy/terraform init
terraform -chdir=deploy/terraform plan -out=preview.tfplan
```

Tinjau plan dan implikasi biaya terlebih dahulu. Perintah berikut membuat infrastruktur dan mengunggah kedua image. Jika region diubah, sesuaikan juga hostname registry. State berada di komputer lokal dan perlu disimpan secara aman. Kredensial kubectl GKE terpisah di `.runtime/gke.yaml`.

```sh
terraform -chdir=deploy/terraform apply preview.tfplan
gcloud auth configure-docker asia-southeast2-docker.pkg.dev
./deploy/scripts/gke.sh deploy
./deploy/scripts/gke.sh demo
```

**Rollback aplikasi.** Periksa riwayat deployment dengan kubectl pada kubeconfig GKE. Pastikan skema database masih kompatibel, lalu gunakan `kubectl --kubeconfig .runtime/gke.yaml -n banking rollout undo deployment/arus` atau padanannya untuk Waspada. Rollback aplikasi tidak membalikkan migrasi database.

**Penghentian biaya.** Mematikan port-forward tidak menghentikan cloud. Setelah backup dan verifikasi project serta konteks, hapus namespace demo jika seluruh data boleh dihapus. Tunggu pelepasan disk, lalu tinjau dan konfirmasi penghancuran resource Terraform. Deletion protection cluster dimatikan untuk sandbox ini. API project tetap aktif ketika resource dihapus.

```sh
kubectl --kubeconfig .runtime/gke.yaml config current-context
kubectl --kubeconfig .runtime/gke.yaml delete namespace banking --wait=true
kubectl --kubeconfig .runtime/gke.yaml get pv
terraform -chdir=deploy/terraform plan -destroy
terraform -chdir=deploy/terraform destroy
```

Periksa sisa disk, image dan resource jaringan di project setelah penghapusan. Demo ini menggunakan HTTP Basic, lalu lintas internal tanpa TLS dan satu replika per database. Penerapan produksi memerlukan desain akses, HA database, backup, pemulihan, observabilitas dan pengujian keamanan lanjutan.
