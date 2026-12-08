# Topoloji A · Prova kartları

Bu kartlar HTTP not servisi projesine özel hazırlandı. Dersin resmi kartlarının metni paylaşılmadı. Yedi prova beş VirtualBox konuğunda tamamlandı. Karşılık gelen kanıtlar `Lab-A-Five-VM-Evidence.zip` arşivinde bulunur.

| Kart | Uygulama | Başarı ölçütü | Kanıt |
| --- | --- | --- | --- |
| KG-01 · Linux istemci | Client1'den sağlık kontrolü yapın, benzersiz bir not ekleyip listeleyin ve WAN HTTPS isteği gönderin. | Sağlık isteği 200, not ekleme 201 döndürür. Aynı not okunur ve WAN isteği Router üzerinden gider. | `03-linux-client-scenario.txt`, `04-firewall-drop-log-and-nat.txt` |
| KG-02 · Windows istemci | Client2 temel profilini ve İnternet HTTPS kontrolünü çalıştırın. | Windows istemcisi kendi benzersiz notunu ekler ve okur. Üç 16 MiB indirme tamamlanır. Ubuntu HTTPS isteği sertifika doğrulamasıyla HTTP 200 döndürür. | `Client2-baseline.txt`, `Client2-internet-https.txt` |
| KG-03 · Kalıcı güvenlik duvarı | Client1 ve Client2'den Server2 TCP/22 bağlantısını deneyin. Router'ı yeniden başlatıp Client1 denemesini tekrarlayın. | Bağlantı iki istemcide engellenir. Açılış kimliği değişir ve yeniden açılıştan sonra varsayılan DROP, engelleme günlüğü ve gerekli HTTP erişimi doğrulanır. | `03-*`, `04-*`, `15-*`–`18-*`, Client2 temel profil günlüğü |
| KG-04 · İstek izi | Server1'de uygulama PID'sine `strace -f` bağlayıp bir not ekleyin. | Soket kabulü, epoll beklemesi, iş parçacığı oluşturma ve SQLite dosyasına erişim kaydedilir. | `11-kernel-request-trace.txt` |
| KA-01 · Servis çökmesi | Server1'de yalnızca not servisi ana sürecini sonlandırın. | systemd yeni PID ile servisi başlatır ve sağlık isteği yeniden 200 döndürür. | `10-service-restart.txt` |
| KA-02 · Ağ bozulması | Router'ın iki LAN çıkışına 40 ms gecikme ve %1 kayıp ekleyin. Her istemcide temel ve bozuk profili ölçün. Ölçüm bittiğinde ayarı kaldırın. | Ham kayıtlarda RTT, paket kaybı ve HTTP verimi bulunur. Gecikme artışı görülür ve iki netem kuralı da kaldırılır. | `05-*`–`09-*`, iki Client2 ölçüm günlüğü |
| KA-03 · Yedekten dönüş | Server1'de şimdiki veriyi yedekleyin. Server2'den SQLite kopyasını ve SHA-256 özetini indirip yerel geri yükleme provası yapın. | Zamanlayıcı etkindir. İndirilen dosya özeti ve SQLite bütünlük kontrolü başarılıdır. Yedekten başlatılan uygulama bilinen test notunu listeler. | `12-backup-and-timer.txt`–`14-restore-rehearsal.txt` |
