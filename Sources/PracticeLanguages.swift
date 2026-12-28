import Foundation

// The sample is shown before any model is installed. Never show a preset
// from another language when a system adds a language we haven't seen.
extension TextLanguage {
    struct NightNotes {
        let header: String
        let lines: [String]

        init(_ header:String,_ title:String,_ first:String,_ second:String,_ third:String) {
            self.header = header
            lines = [title,first,second,third]
        }
    }

    private static let notes: [String:NightNotes] = [
        "zh-Hans": .init("观星笔记","观赏夜空","留出 20 分钟，让眼睛适应黑暗。","用红光灯查看星图。","朝北望去，寻找北斗七星。"),
        "zh-Hant": .init("觀星筆記","觀賞夜空","留出 20 分鐘，讓眼睛適應黑暗。","用紅光燈查看星圖。","朝北望去，尋找北斗七星。"),
        "en": .init("Field notes","Viewing the night sky","Give your eyes 20 minutes to adjust to the dark.","Use a red light to read your star chart.","Look north to find the Big Dipper."),
        "ja": .init("観察ノート","夜空を眺める","暗闇に目が慣れるまで20分待ちましょう。","星図を見るときは赤いライトを使いましょう。","北を向いて北斗七星を探しましょう。"),
        "ko": .init("관측 일지","밤하늘 관찰하기","눈이 어둠에 적응하도록 20분간 기다리세요.","별자리를 볼 때는 붉은 조명을 사용하세요.","북쪽을 바라보며 북두칠성을 찾아보세요."),
        "fr": .init("Carnet de terrain","Observer le ciel nocturne","Laissez vos yeux s’habituer au noir pendant 20 minutes.","Lisez votre carte du ciel à la lumière rouge.","Cherchez la Grande Casserole au nord."),
        "es": .init("Notas de campo","Observar el cielo nocturno","Deja que tus ojos se adapten a la oscuridad durante 20 minutos.","Usa una luz roja para leer tu mapa estelar.","Mira al norte para encontrar el Gran Carro."),
        "de": .init("Feldnotizen","Den Nachthimmel beobachten","Gib deinen Augen 20 Minuten Zeit für die Dunkelheit.","Lies die Sternkarte bei rotem Licht.","Suche im Norden nach dem Großen Wagen."),
        "it": .init("Appunti","Osservare il cielo notturno","Lascia che gli occhi si abituino al buio per 20 minuti.","Leggi la mappa stellare con una luce rossa.","Guarda a nord per trovare il Grande Carro."),
        "pt": .init("Notas de campo","Observar o céu noturno","Dê aos olhos 20 minutos para se adaptarem ao escuro.","Use uma luz vermelha para ler a carta celeste.","Olhe para o norte para encontrar o Grande Carro."),
        "ru": .init("Полевые заметки","Наблюдение за ночным небом","Дайте глазам 20 минут, чтобы привыкнуть к темноте.","Читайте звёздную карту при красном свете.","Ищите Большой Ковш на севере."),
        "uk": .init("Польові нотатки","Спостереження за нічним небом","Дайте очам 20 хвилин, щоб звикнути до темряви.","Розглядайте зоряну карту при червоному світлі.","Шукайте Великий Віз на півночі."),
        "nl": .init("Veldnotities","De nachtelijke hemel bekijken","Laat je ogen 20 minuten aan het donker wennen.","Bekijk de sterrenkaart bij rood licht.","Kijk naar het noorden om de Steelpan te vinden."),
        "pl": .init("Notatki z terenu","Obserwacja nocnego nieba","Daj oczom 20 minut na przyzwyczajenie się do ciemności.","Czytaj mapę nieba przy czerwonym świetle.","Szukaj Wielkiego Wozu na północy."),
        "tr": .init("Saha notları","Gece gökyüzünü gözlemlemek","Gözlerinizin karanlığa alışması için 20 dakika bekleyin.","Yıldız haritanızı kırmızı ışıkta okuyun.","Büyük Kepçe’yi bulmak için kuzeye bakın."),
        "ar": .init("ملاحظات ميدانية","مراقبة سماء الليل","امنح عينيك 20 دقيقة للتكيف مع الظلام.","استخدم ضوءًا أحمر لقراءة خريطة النجوم.","انظر إلى الشمال للعثور على بنات نعش الكبرى."),
        "hi": .init("अवलोकन नोट्स","रात के आकाश का अवलोकन","आँखों को अँधेरे का अभ्यस्त होने के लिए 20 मिनट दें।","तारों का नक्शा देखने के लिए लाल रोशनी का उपयोग करें।","सप्तर्षि को खोजने के लिए उत्तर की ओर देखें।"),
        "id": .init("Catatan lapangan","Mengamati langit malam","Biarkan mata beradaptasi dengan gelap selama 20 menit.","Gunakan lampu merah untuk membaca peta bintang.","Lihat ke utara untuk menemukan Biduk."),
        "th": .init("บันทึกภาคสนาม","การดูท้องฟ้ายามค่ำคืน","ให้เวลาดวงตาปรับตัวกับความมืด 20 นาที","ใช้ไฟสีแดงอ่านแผนที่ดาว","มองไปทางทิศเหนือเพื่อหากลุ่มดาวกระบวยใหญ่"),
        "vi": .init("Ghi chép thực địa","Quan sát bầu trời đêm","Hãy để mắt thích nghi với bóng tối trong 20 phút.","Dùng đèn đỏ để xem bản đồ sao.","Nhìn về hướng bắc để tìm chòm sao Bắc Đẩu.")
    ]

    var nightNotes: NightNotes? { Self.notes[rawValue] ?? Self.notes[code] }
    var sample: String {
        switch self {
        case .chinese: return "重新启动应用后，更改将生效。"
        case .english: return "Your changes will take effect after you restart the app."
        case .japanese: return "アプリを再起動すると変更が反映されます。"
        default: return nightNotes?.lines[1] ?? regionNames.lines[1]
        }
    }

    // Localized geography provides a matched set for additional model languages.
    var regionNames: NightNotes {
        let display = Locale(identifier:rawValue)
        func region(_ code:String) -> String { display.localizedString(forRegionCode:code) ?? code }
        return .init(region("001"),region("150"),region("FR"),region("IT"),region("ES"))
    }
}

extension TranslationDirection {
    var hasDetailedExamples: Bool {
        let languages: Set<TextLanguage> = [.english,.japanese,.chinese]
        return languages.contains(source) && languages.contains(target)
    }

    var notes: (TextLanguage.NightNotes,TextLanguage.NightNotes) {
        if let from = source.nightNotes, let to = target.nightNotes { return (from,to) }
        return (source.regionNames,target.regionNames)
    }
}
