# Topoloji A · Beş sanal makineli ağ laboratuvarı

Server1, SQLite üzerinde çalışan bir HTTP not servisi sunar. Server2 gecelik yedekleri saklar. Client1 ve Client2, Router üzerinden not ekler, okur ve ağı ölçer.

**Kapsam ve durum.** İlk iki görsel aynı gereksinimleri içeriyor. Üçüncü görsel önceki dönemin Web ve FTP rollerini gösteriyor. Bu pakette güncel Server1 ve Server2 rolleri uygulandı. Proje özgürce seçildiği için Server1'de HTTP not servisi kullanıldı. Projeye özel [prova kartları](Rehearsal-Cards.md) hazırlandı. Dersin resmi kartlarının metni paylaşılmadı.

**Doğrulama.** Beş VirtualBox konuğu kuruldu ve sınandı. Router yeniden açıldıktan sonra DROP kuralları etkin kaldı. systemd çöken servisi yeni süreçle başlattı. Server2'deki SQLite yedeği geri yüklenip uygulamadan okundu. Linux ve Windows istemcileri ayrı ayrı not ekleyip listeledi. Her istemci iki profilde de üç indirmeyi tamamladı.

| İstemci ve profil | Ortalama RTT | ICMP kaybı | Ortanca HTTP verimi |
| --- | ---: | ---: | ---: |
| Client1 · temiz | 8,229 ms | %0 | 255,600 Mbit/s |
| Client1 · bozulmuş | 84,459 ms | %3,33 | 2,213 Mbit/s |
| Client2 · temiz | 4 ms | %0 | 152,809 Mbit/s |
| Client2 · bozulmuş | 84 ms | %0 | 2,961 Mbit/s |

Client2'nin bozulmuş profildeki 30 ICMP isteğinin tamamı yanıt aldı. Router'ın iki LAN çıkışındaki `tc netem` ayarları ile sayaçları ayrı kayıtlarda görülebilir. Ölçüm sonunda ağ bozulması kaldırıldı. Ana makinedeki Client2 kurulumu Windows 11 Enterprise LTSC değerlendirme sürümünü kullanır. Konuk, etkinleştirmenin 8 Mart 2027'de sona ereceğini bildirdi.

| Makine | İşletim sistemi | Ağ ve IPv4 | Ağ geçidi |
| --- | --- | --- | --- |
| Router | Ubuntu Server 24.04 x64 | LAN1 `192.168.101.251/24`, LAN2 `192.168.102.251/24`, VirtualBox NAT üzerinden DHCP | NAT DHCP |
| Server1 | Ubuntu Server 24.04 x64 | LAN1 `192.168.101.5/24` | `192.168.101.251` |
| Server2 | Ubuntu Server 24.04 x64 | LAN1 `192.168.101.6/24` | `192.168.101.251` |
| Client1 | Ubuntu Server 24.04 x64 | LAN2 `192.168.102.5/24` | `192.168.102.251` |
| Client2 | Windows 11 x64 | LAN2 `192.168.102.6/24` | `192.168.102.251` |

```text
Server1 ─┐                      ┌─ Client1
         LAN1 ───── Router ──── LAN2
Server2 ─┘             │        └─ Client2
                 VirtualBox NAT
                       │
                    Internet
```

## Kurulum

1. Windows ana makinede Oracle VirtualBox 7.2 x64, PowerShell 7.2+ ve Windows OpenSSH istemcisi gerekir. Sanal makinelere toplam 7,25 GiB konuk belleği atanır. Client2 için lisanslı Windows 11 x64 kurulum medyası veya Microsoft değerlendirme ISO'su gerekir. Okulun sağladığı kurulum medyası varsa onu kullanın. [VirtualBox indirmeleri](https://www.virtualbox.org/wiki/Downloads) · [Windows 11 Enterprise değerlendirme medyası](https://www.microsoft.com/en-us/evalcenter/download-windows-11-enterprise)
2. Paketi açın. `Lab-A` klasöründe PowerShell 7 ile aşağıdaki komutu çalıştırın. Betik Ubuntu imajını Canonical'dan indirir, SHA-256 özetini denetler, dört Linux konuğunu cloud-init ile hazırlar ve Windows kurulum medyasını Client2'ye bağlar. Önceden indirilmiş resmi Ubuntu 24.04 amd64 VMDK için isteğe bağlı `-UbuntuVmdk` kullanılabilir. [Ubuntu imajları](https://cloud-images.ubuntu.com/releases/noble/release/) · [NoCloud veri kaynağı](https://docs.cloud-init.io/en/latest/reference/datasources/nocloud.html)

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\Build-Lab.ps1 -WindowsIso 'C:\ISO\Windows11-x64.iso' -Start
```

3. Açılan Client2 konsolunda Windows'u 64 GiB sanal diske kurun ve ilk oturumu tamamlayın. Yerel veya kurum hesabı desteği kullanılan Windows sürümüne göre değişir. Kurulum medyasını çıkarın, `LABFILES` birimini takılı tutun. Konukta Windows PowerShell'i yönetici olarak açın ve aşağıdaki komutları çalıştırın.

```powershell
$tools = (Get-Volume -FileSystemLabel LABFILES).DriveLetter + ':\'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $tools 'Configure-Client2.ps1')
```

   Windows ilk kurulum ekranı ağ erişimi istiyorsa ve `Shift+F10` komut istemi kullanılabiliyorsa `powershell.exe -NoProfile` açıp aynı iki komutla LAN2 adresini ilk oturumdan önce yapılandırın. Router'ın ilk açılışını tamamlamasını bekleyin.

4. Ana makinede testleri başlatın. Betik dört Linux makinesinin ilk açılışını bekler. Windows istemcisi hazır olduğunda `-IncludeWindows` ile iki ölçüm penceresini eşleştirin.

```powershell
.\Test-Lab.ps1 -IncludeWindows
```

   İstendiğinde aşağıdaki komutu **Client2 içinde** çalıştırın. İlk durakta `baseline`, ikinci durakta `impaired` kullanın. Her çalıştırma bitince ana makinedeki betikte Enter'a basın. Sonunda Client2'nin `Documents\Lab-A-evidence` klasöründeki iki metin dosyasını ana makinedeki `state\evidence-*` klasörüne kopyalayın. Windows konsolunda VirtualBox paylaşımlı klasörleri kullanmak için konukta Guest Additions kurulmuş olmalıdır. Alternatif olarak Windows'taki sonuçları ve komutları ekran görüntüsüyle belgeleyebilirsiniz.

```powershell
$tools = (Get-Volume -FileSystemLabel LABFILES).DriveLetter + ':\'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $tools 'Test-Client2.ps1') -Profile baseline
```

Ana makine yönetim erişimi için `ssh.exe -F .\state\ssh_config Router`, `Server1`, `Server2` veya `Client1` kullanın. `state` klasörü özel SSH anahtarları ve sanal diskleri içerir. Teslimde ölçüm ve günlük dosyalarını kullanın. Derleme yarıda kesilirse mevcut sanal makineleri koruyarak kullanılmamış bir `-StatePath` ve `-Prefix` seçebilirsiniz. İlk kopya çalışıyorsa ayrıca kullanılmamış bir `-SshPort` seçin.

Desteklenen bir Windows ISO'suyla gözetimsiz kurulum için Linux konuklarını `Build-Lab.ps1 -LinuxOnly -Start` ile başlatın. Ardından `Add-Client2.ps1 -Iso <iso-yolu>` çalıştırın. Client2 açılıp Guest Additions hazır olduğunda kurulum medyasını sanal DVD sürücüsünden çıkarın ve `Test-Lab.ps1 -Client2PasswordFile .\state\client2-password` ile Windows ölçümlerini de ana makineye kaydedin. `client2-password` dosyası konuk parolasını içerir.

## Trafik ve servis

Router üç filtre zincirinde varsayılan `DROP` uygular. Kurallar `/etc/nftables.conf` içinde saklanır. `nftables.service` açılışta bunları yükler. Düşen paketlerin sayacı tutulur ve çekirdek günlükleri hız sınırlı yazılır. Router'ın WAN çıkışında iki LAN ağı kaynak NAT ile maskelenir.

| Akış | İzin |
| --- | --- |
| Client1 ve Client2 → Server1 | TCP 8080, ICMP echo |
| Server1 → Server2, LAN1 içinde | SFTP TCP 22. Server2 yalnızca yedekleme anahtarıyla ve Server1 kaynak adresinden yedek hesabına izin verir. |
| Router ve dört uç → WAN | İki yapılandırılmış çözücüye UDP/TCP 53, genel adreslere TCP 443 |
| Client2 → Ubuntu HTTPS sertifika altyapısı | Ubuntu'nun mevcut Let's Encrypt sertifika zincirindeki doğrulama uçlarının çözümlenen IPv4 adreslerine TCP 80. Router adresleri `lab-windows-ca.timer` ile beş dakikada bir yeniler. |
| Windows ana makine → Router | `127.0.0.1:2225` üzerinden Router TCP 22. Router, Linux konuklarının SSH yönetimine geçit sağlar. |
| Router WAN DHCP ve yanıt trafiği | DHCP istemcisi ve kurulmuş akışların dönüş trafiği |

Server1'de `lab-notes.service`, `lab-notes` kullanıcısıyla çalışır. Servis hata sonrası iki saniye içinde yeniden başlatılmak üzere yapılandırılır. Bellek sınırı 128 MiB, CPU kotası bir çekirdeğin %80'i, görev sınırı 64'tür. `NoNewPrivileges=yes`, `ProtectSystem=strict`, `PrivateTmp=yes` ve `ProtectHome=yes` birim dosyasındadır. Yazılabilir servis verisi `/var/lib/lab-notes` altındadır.

HTTP uçları `GET /health`, `POST /notes` (örnek gövde `{"text":"Deneme"}`), `GET /notes` ve `GET /payload` (tam 16 MiB) şeklindedir.

## Yedek ve geri dönüş

`lab-notes-backup.timer` her gece 02.00'de (Europe/Istanbul) çalışır. `Persistent=true` kapalıyken kaçırılan çalıştırmayı açılışta telafi eder. Betik SQLite'ın çevrimiçi yedekleme API'siyle tutarlı bir kopya alır. Server2'ye SFTP ile aktarır ve SHA-256 dosyasını en son yayımlar. Tam yedek, Server2'de `/srv/lab-backup/snapshots` altında aynı ada sahip `.sqlite` ve `.sqlite.sha256` çifti olarak görünür.

Server1'de `sudo systemctl start lab-notes-backup.service` ile elle yedek alınabilir. `sudo lab-notes-restore <dosya-adı>` yedeği Server2'den alır, SHA-256 ve `PRAGMA integrity_check` denetimlerinden geçirir. Ayrı bir yerel uygulama örneğinde geri yüklenen SQLite kopyasını açıp `GET /notes` ile sınar. Gerçek bir geri yükleme gerektiğinde aynı komuta `--apply` eklenir. Bu seçenek canlı servisi durdurup veritabanını değiştirir, önceki kopyayı saklar ve yeni kopya sağlık kontrolünü geçemezse önceki kopyayı geri yükler.

## Ölçüm ve çekirdek izi

Her istemci iki profilde aynı Server1 adresine 30 ICMP isteği ve üç HTTP indirmesi yapar. Başarılı indirmeler için HTTP kodu, bayt, saniye, bayt/s ve Mbit/s yazılır. Bir indirme başarısızsa ham çıktıda görünür. Baseline ve impaired sonuçlarını RTT, ICMP kaybı ve başarılı indirmelerin ortanca Mbit/s değeri üzerinden karşılaştırın. Ölçülen artış sanal makine yüküne de bağlıdır. İki çıkış arayüzüne uygulanan 40 ms gecikme gidiş-dönüş için yaklaşık 80 ms ekler. %1 kayıp her yönde ayrı uygulanır. Router betiği, bozulmuş profil ölçümü bitince iki arayüzde de qdisc ayarını kaldırır.

`11-kernel-request-trace.txt` içindeki `strace -f` kaydı bir POST isteğinin ağ ve dosya işlemlerini gösterir. `accept4` gelen bağlantıyı kabul eder. `epoll_wait` dinleme soketindeki hazır olma olayını bekler. `clone` veya `clone3` istek iş parçacığını oluşturur. `openat`, dosya yazma ve eşitleme çağrıları SQLite veritabanını ve günlüğünü gösterir.

## Prova ve kanıt listesi

| Gereksinim | Dosya veya kontrol |
| --- | --- |
| Topoloji, rotalar ve NAT | `01-router-addresses-firewall.txt`, `04-firewall-drop-log-and-nat.txt` |
| systemd ayarları ve süreç arızası | `02-service-settings.txt`, `10-service-restart.txt` |
| Client1 ve Client2 kullanımı | `03-linux-client-scenario.txt`, `Client2-baseline-*.txt` |
| Windows İnternet HTTPS ve sertifika doğrulaması | `Client2-internet-https.txt` |
| Gecikme, kayıp ve verim | `05-client1-baseline.txt`, `06-netem-settings.txt`–`09-netem-cleanup.txt`, iki Client2 ölçüm dosyası |
| Gecelik zamanlayıcı, Server2 verisi ve geri dönüş | `12-backup-and-timer.txt`–`14-restore-rehearsal.txt` |
| Sistem çağrıları | `11-kernel-request-trace.txt` |
| Router yeniden başlatıldıktan sonra kalıcı DROP | `15-router-reboot.txt`–`18-firewall-drop-after-reboot.txt` |
| Projeye özel KG ve KA prova kartları | [Kartlar ve kanıt eşleştirmesi](Rehearsal-Cards.md) |

İlk açılış sorunu olduğunda SSH çalışıyorsa ilgili konukta `sudo cloud-init status --long`, `sudo journalctl -u cloud-final -b` ve `sudo tail -n 100 /var/log/cloud-init-output.log` ile hata ayrıntılarına bakın. Router ölçümü yarıda kesildiyse `ssh.exe -F .\state\ssh_config Router 'sudo lab-netem off'` ile normal profili geri yükleyin.
