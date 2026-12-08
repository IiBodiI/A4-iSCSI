# BMU1301 024 · A4 iSCSI

Server2, 192.168.101.6 adresinde LIO iSCSI hedefini ve NFSv4 paylaşımını sunar. Client1, 256 MiB LUN’u ext4 ile kullanır. Client2, 128 MiB ayrı LUN’u NTFS ile kullanır. Test aygıtları, 96 MiB kesinti LUN’u ve 64 MiB ortak ext4 LUN’udur. Linux iSCSI ve NFS dosya ağaçları ayrı 128 MiB Server2 LUN’una arşivlenir. Windows projesinin dosyaları, Client2 görevi tarafından Server2’ye ayrı bir ZIP arşivi olarak gönderilir.

## Kurulum

1. ZIP’i açın. Paketteki `A4-iSCSI` ve `Lab-A` klasörlerini yan yana bırakın. Windows ana makinesinde VirtualBox, PowerShell 7.2 veya üstü, OpenSSH istemcisi ve Windows 11 kurulum ISO’su gerekir. Paket sanal makine diskleri veya Windows kurulum medyası içermez. PowerShell’de aşağıdaki komutu çalıştırın. Router bu profilde iSCSI kuralları, Windows sertifika yenileme zamanlayıcısı ve `lab-netem` aracıyla kurulur. Eski HTTP not hizmeti bu profilde kurulmaz.

   ```powershell
   .\Lab-A\Build-Lab.ps1 -IscsiProject -WindowsIso 'C:\ISO\Windows11-x64.iso' -Start
   ```

   Client2’de Windows’u kurun. `LABFILES` biriminden `Configure-Client2.ps1` betiğini yönetici PowerShell’inde çalıştırın. Aynı birim Windows iSCSI ve yedek betiklerini de içerir. Mevcut bir labı koruyarak yeni bir kopya kurmak için kullanılmamış `-StatePath`, `-Prefix` ve `-SshPort` değerlerini kullanın. Linux konuk yönetim bağlantıları, kullanılan durum dizinindeki `ssh_config` dosyasındadır.
2. Server2’ye `targetcli-fb nfs-kernel-server`, Client1’e `open-iscsi nfs-common fio strace`, Server1’e `open-iscsi` kurun. Router, paket kurulum trafiği için DNS ve HTTPS’ye izin verir. Ubuntu paket kaynakları HTTP kullanıyorsa önce bunları HTTPS’ye alın. Server2’de `sudo modprobe iscsi_target_mod` ve `sudo modprobe nfsd` çalıştırın. Modüllerin eksik olduğu çekirdekte `linux-modules-extra-$(uname -r)` paketini kurun. Linux başlatıcı IQN’lerini `/etc/iscsi/initiatorname.iscsi` dosyasından, Windows IQN’sini yönetici PowerShell’inde `Get-InitiatorPort` çıktısından alın. Server2’de ayrı başlatıcı IQN’leriyle `sudo python3 configure-target.py CLIENT1_IQN CLIENT2_IQN SERVER1_IQN` çalıştırın.
3. Server2’de `/srv/bmu024-nfs` dizinini ölçüm kullanıcısına yazılabilir yapın, `bmu024.exports` dosyasını `/etc/exports.d` altına yerleştirin ve `sudo exportfs -ra` çalıştırın.
4. Client1’de `sudo bash connect-linux.sh linux` çalıştırın. Yalnız yeni ve boş 256 MiB LUN üzerinde ext4 oluşturun ve `BMU024LINUX` etiketi verin. Aygıtı `/mnt/bmu024-iscsi` altına bağlayın ve labadmin kullanıcısına yazma izni verin. `192.168.101.6:/srv/bmu024-nfs` paylaşımını NFSv4.2 ile `/mnt/bmu024-nfs` altına bağlayın. Windows’ta `client2.ps1` betiğini konuk yöneticisi olarak çalıştırın. Betik hedefi kalıcı olarak kaydeder. Client2’yi yeniden başlatıp `BMU024WIN` biriminin yeniden bağlandığını doğrulayın.
5. Linux yedeği için `connect-linux.sh backup` ile ayrı hedefe bağlanın. Yalnız yeni ve boş yedek LUN’una ext4 oluşturup `BMU024BACKUP` etiketi verin. `/mnt/bmu024-backup` altına bağlayın ve labadmin kullanıcısına yazma izni verin. Betikleri `/usr/local/sbin/bmu024-connect` ve `/usr/local/sbin/bmu024-backup` adlarıyla yürütülebilir olarak kurun. Birimleri `/etc/systemd/system` altına kopyalayıp `systemctl daemon-reload` ve `systemctl enable --now bmu024-backup.timer` çalıştırın. Geri dönüş kontrolü için Linux test dosyası mevcutken `sudo bmu024-backup --verify` çalıştırın.
6. Server2’de `check-target.py` dosyasını `sudo install -D -m 0644 check-target.py /usr/local/lib/bmu024/check-target.py` ile kurun. `bmu024-target-monitor.service` dosyasını `/etc/systemd/system` altına kopyalayın. `sudo systemctl daemon-reload` ve `sudo systemctl enable --now bmu024-target-monitor.service` çalıştırın.
7. `lio-hardening.conf` dosyasını Server2’de `/etc/systemd/system/rtslib-fb-targetctl.service.d/50-bmu024.conf` olarak kurun. `systemctl daemon-reload` ve `systemd-analyze verify rtslib-fb-targetctl.service` çalıştırın. Hedefi yeniden başlatma doğrulamasını istemci yazmaları durduğunda yapın. Ubuntu’nun `targetctl` programı yapılandırmayı yüklerken root yetkisini zorunlu kılar. Ayrı kullanıcıyla çalışan servis hedef izleyicisidir.

## Windows yedeği

1. Client2’de `%LOCALAPPDATA%\BMU024Backup` altında projeye özel bir Ed25519 anahtar çifti oluşturun ve `backup-windows.ps1` betiğini buraya kopyalayın. Sunucunun SSH ana bilgisayar anahtarını Server2 konsolundan doğrulayıp aynı dizindeki `known_hosts` dosyasına yazın.
2. Server2’de anahtarın açık kısmını parolasız, projeye özel `bmu024-winbackup` hesabına tanımlayın. `authorized_keys` satırına `restrict,from="192.168.102.6",command="/usr/local/lib/bmu024/receive-windows-backup.py"` seçeneklerini ekleyin. Alıcıyı belirtilen yola, arşiv dizinini `/srv/bmu024-windows-backup` yoluna kurun. Yalnız bu hesap arşiv dizinine yazabilmelidir. `windows-backup-sshd.conf` dosyasını SSH yapılandırmasının sonundan ekleyin, `sshd -t` ile doğrulayıp SSH yapılandırmasını yeniden yükleyin.
3. Client2’de kaynak NTFS birimi bağlıyken yedek betiğini çalıştırın. `register-windows-backup.ps1` ile 02.00 görevini kaydedin. Server2’de oluşan `latest.zip` dosyasını geçici bir dizine açın ve kaynak dosyalarla SHA-256 özetlerini karşılaştırın. Görevin çalışması için VM açık ve kaynak birim bağlı olmalıdır.

## Rehearsal cards and evidence

| Card | Check | Evidence |
| --- | --- | --- |
| KG-01 | Linux iSCSI disk, ext4 mount and syscall trace | linux-device.txt |
| KG-02 | Separate Windows LUN and NTFS write/read | windows.txt |
| KG-03 | NFS and iSCSI comparison, five runs each | measure.csv |
| KG-04 | Default DROP, iSCSI, NFSv4 and NAT after a reboot | firewall-reboot.txt |
| KA-01 | iSCSI write interrupted by Router packet drops | interrupt.txt |
| KA-02 | Scratch LUN mounted by two ext4 instances and checked offline | shared.txt |
| KA-03 | Five iSCSI writes per network profile | netem-repeat.txt |
| KA-04 | Nightly backup configured and both restored file trees compared with their sources | backup-full.txt |

Ek kanıtlar `service.txt` dosyasında izleyicinin systemd özelliklerini ve yeniden başlamasını, `syscalls.txt` dosyasında Client1 tanı işleminin TCP, epoll, iş parçacığı ve dosya çağrılarını gösterir.

On Client1, run `measure.sh` to repeat the paired performance comparison. For a network interruption, connect the `interrupt` LUN, start `interrupt-writer.sh` on Client1 and run `interrupt-router.sh` on Router once writing begins. For the shared experiment, use a fresh `shared-scratch` LUN. Format it once, mount it on both authorized Linux VMs, run the two writes, unmount both copies, log out from one initiator, and run the read-only file-system check from the other. The interrupted and shared experiments use dedicated disposable data.

Normal ağ ölçümü için Router’da `sudo lab-netem off` çalıştırın. Client1’de `for i in 1 2 3 4 5; do bash measure-network-profile.sh || break; done` çalıştırın. Router’da `sudo lab-netem on` çalıştırıp Client1 komutunu tekrarlayın. Router sayaçlarını `sudo lab-netem show` ile kaydedin ve test bitince, hata olsa bile, `sudo lab-netem off` ile normal profile dönün.
