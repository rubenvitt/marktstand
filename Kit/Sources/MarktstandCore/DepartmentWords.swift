/// Wortschatz für `departmentByRule`, je Abteilung. „x“ gilt allein und als Ende eines Kompositums,
/// „=x“ nur allein, „-x“ nur als Ende. Das längste passende Ende gewinnt, Ausnahmen stehen also als längeres Wort
/// in ihrer eigenen Abteilung. Namen aus dem Katalog kommen zur Laufzeit dazu und fehlen hier meist.
let departmentWords: [(Department, String)] = [
    (.produce, """
        beere beeren kohl pilz rübe rüben rübchen wurzel knollen =salat schnittsalat eichblattsalat endiviensalat \
        wildkräutersalat eissalat =endivie =endivien =radicchio =lollo artischocke artischocken topinambur \
        schwarzwurzeln steckrübe kohlrübe okra stielmus rübstiel shiitake steinpilze edamame bärlauch zitronengras \
        kaffirlimettenblätter kumquat kumquats papaya papayas litschi litschis lychee physalis drachenfrucht \
        pitahaya guave guaven karambole quitte quitten mirabellen pomelo pomelos tangerinen blutorange cranberries \
        preiselbeeren kaktusfeige kaktusfeigen babyananas kochbanane jackfruit majoranzweige zitronenmelisse melisse \
        sauerampfer brunnenkresse schoten stangenbohnen dickebohnen saubohnen wachsbohnen brechbohnen \
        schnippelbohnen spargelbohnen bataviasalat friseesalat postelein pimientos jalapenos jalapeño habanero \
        peperoncino mini-paprika romanesco stängelkohl schwarzkohl palmkohl zuckermelone galiamelone cantaloupe \
        netzmelone satsuma mispel mispeln kiwibeeren sanddorn aroniabeeren holunderblüten curryblätter thaibasilikum \
        zitronenthymian minzzweige weizengras mairübchen ramiro cherimoya durian tamarinde plantain \
        wasserkastanien bohnensprossen alfalfa wurzelgemüse
        """),
    (.bakery, """
        brot weckerl laugengebäck laugenecke laugenecken laugenknoten schnecke schnecken strudel hörnchen =zopf \
        nusszopf mandelhörnchen nussecke nussecken franzbrötchen windbeutel puddingbrezel apfeltasche apfeltaschen \
        quarktasche quarktaschen kipferl focaccia grissini pfannkuchen eierkuchen gugelhupf brownie brownies \
        cupcakes biskuitrolle marmorkuchen tortelett torteletts brioche buns osterzopf hefekranz hefeteilchen \
        filinchen fladen pita wrap tortilla kornspitz röggelchen kaisersemmel doppelsemmel zwiebelkuchen laib \
        toasties englische-muffins streuseltaler hefeschnecke puddingteilchen rosinenbrötchen rosinenstuten stuten \
        splitterbrötchen bauernlaib kastenbrot fougasse früchtebrot stangenbrot osterlamm mohnstrudel
        """),
    (.meat, """
        hack würste filet filets schwein keule keulen schenkel braten roulade geschnetzeltes medaillons haxe haxen \
        eisbein hüftsteak tafelspitz beinscheibe beinscheiben suppenknochen markknochen ragout innereien carpaccio \
        tatar tartar sülze presskopf blutwurst cabanossi kabanos landjäger krakauer debreziner bierschinken \
        jagdwurst schinkenspeck lardo pancetta =coppa serrano pfefferbeißer =knacker mettenden schaschlik \
        fleischspieße hähnchenspieße grillspieße frikassee hirsch wildschwein kaninchen fasan pute truthahn =rind \
        rindfleisch zander karpfen barsch rotbarsch wolfsbarsch wels thunfischsteak schwertfisch steinbutt seezunge \
        pangasius tilapia aal sprotten kieler-sprotten bückling rollmops rollmöpse bismarckhering bratheringe hering \
        heringe kaviar surimi meeresfrüchte venusmuscheln jakobsmuschel flusskrebse langusten oktopus \
        sardellenfilets weinbergschnecken gelbwurst bierwurst schinkenwurst sülzwurst zungenwurst cervelat \
        cervelatwurst plockwurst zwiebelwurst nürnberger currywurst merguez salsiccia nduja speckstreifen \
        katenschinken schwarzwälder-schinken serranoschinken ibérico roastbeef entrecote rumpsteak rib-eye \
        flanksteak tomahawk ossobuco schweinshaxe krustenbraten sauerbraten hackbraten pulled-pork spanferkel \
        putenrollbraten hähnchengeschnetzeltes innenfilet =wings drumsticks stubenküken perlhuhn straußenfleisch \
        =bison frikadellenteig fleischbällchen köttbullar kebab saibling schleie hecht rotzunge steinbeißer \
        viktoriabarsch kalmare calamares langustinen stremellachs graved-lachs fischfrikadellen fischfilet \
        räucherfisch makrelen sardine matjesfilet kochwurst pinkel grützwurst rostbraten
        """),
    (.chilled, """
        yoghurt burrata -eier -salat eiersalat reisdrink kokosdrink ayran skyr molkedrink =rahm sprühsahne \
        crème-double gorgonzola gruyère appenzeller tilsiter havarti pecorino pecorino-romano munster münsterkäse \
        babybel obatzda obatzter esrom scamorza stracciatella tête-de-moine morbier quiche -teig filoteig yufkateig \
        strudelteig tempeh seitan tiramisu mousse grießpudding rote-grütze aioli tapenade antipasti \
        frischkäsezubereitung sojacuisine schlagcreme kaffeedrink crème-légère rahmjoghurt =vla quarkspeise \
        quarkcreme joghurtcreme fruchtzwerge actimel almighurt tzatziki =dip =dips eiersatz veggieschnitzel frischei \
        bunte-eier ziegenfrischkäse ziegenmilch schafsmilch butterflöckchen landliebe fondue käsefondue comté \
        allgäuer romadur weinkäse cambozola caprice-des-dieux taleggio mozzarellakugeln feta hirtenkäse balkankäse \
        kochkäse sandwichcreme latte-macchiato eiskaffee milchkaffee chai-latte sojapudding haferjoghurt \
        kokosjoghurt mandeljoghurt barista hafer-barista spargelcreme käsespätzle
        """),
    (.frozen, """
        eis beereis wassereis zuckereis milcheis eistorte eiswaffeln softeis kartoffeltaschen kartoffelröstis \
        backfisch sundae magnum cornetto calippo wassereisstangen eisbecher eisriegel fischburger kartoffelspalten \
        ofenkartoffelspalten twister potato-wedges steakhousefries süßkartoffelpommes fertigpizza steinofenpizza \
        pizzaschnecken buttergemüse kaisergemüse wokgemüse
        """),
    (.pantry, """
        reis mehl salz öl soße sauce soßen saucen senf flocken gewürz gewürze -mus bouillon fond graupen grütze \
        schrot kleie weizenkleie haferkleie grünkern buchweizen dinkel gerste samen leinsaat saaten bohnen kerne \
        chutney relish paste würze tee cappuccinopulver getreidekaffee dicksaft limettensaft mandelbutter nussbutter \
        kakaobutter senfgurken salzgurken silberzwiebeln perlzwiebeln artischockenherzen sardellen anchovis \
        dosenwurst corned-beef soßenbinder tortenguss sahnesteif vanilleextrakt backoblaten oblaten aroma \
        marzipanrohmasse hirschhornsalz pottasche sauerteig sauerteigextrakt glasur kuchenglasur zuckerguss \
        zuckerschrift dekorstreusel agar-agar flohsamenschalen flohsamen maissirup zuckerrübensirup rübensirup \
        rübenkraut dattelsirup glukosesirup reissirup karamellsirup zuckerrübenkraut apfelkraut aufstrich lemon-curd \
        nussmus backobst piment kardamom sternanis anis fenchelsamen wacholderbeeren safran cayennepfeffer \
        garam-masala bohnenkraut beifuß ras-el-hanout zimtstange senfkörner sesamkörner nelkenpulver bockshornklee \
        ingwerpulver zwiebelpulver tomatenflocken kräutersalz fleischwürzer grillgewürz brathähnchengewürz nori \
        noriblätter wakame algen algenblätter sushireis reispapier wasabi teriyaki hoisin austernsoße fischsoße \
        sambal kokoscreme tacos tacoschalen croutons falafelmischung kartoffelpulver orzo rigatoni conchiglie \
        cannelloni tortiglioni linguine macaroni orecchiette fettuccine vermicelli paranüsse pekannüsse macadamia \
        macadamianüsse mandelstifte mandelblättchen haselnusskrokant bratkartoffelgewürz chili-con-carne \
        sojaschnetzel sojagranulat kapernäpfel -kompott hefeflocken panko spätzlemehl kandis kandiszucker xylit \
        erythrit stevia agavensirup kokosblütenzucker vanillepaste vanillemark tonkabohne tonkabohnen kakaonibs \
        backtriebmittel weizengrieß dinkelgrieß grünkernschrot kichererbsenmehl harissa tandoori gyrosgewürz \
        pommesgewürz hähnchengewürz lebkuchengewürz spekulatiusgewürz chilifäden mohn cashewmus mandelmus \
        haselnussmus schwarzkümmel estragonessig rotweinessig sherryessig branntweinessig hefebrühe rinderbrühe \
        hühnerbrühe =miso sojabohnen mungbohnen cannellinibohnen pintobohnen berglinsen belugalinsen schälerbsen \
        erbswurst kapernbeeren letscho ajvar gewürzgurkensticks mixed-pickles pickles piccalilli relishes \
        tomatenpassata bruschetta pizzasoße bolognese arrabbiata kloßpulver knödelpulver reisgericht \
        fünf-minuten-terrine trockenpflaumen trockenaprikosen soft-aprikosen cranberrys kokosmehl frittierfett \
        cappuccino matcha rooibos rotbusch =chai kamille malzkaffee zichorienkaffee ovomaltine kaba hagebuttentee \
        cerealien smacks frosties choco-krispies overnight-oats nougatcreme zwiebelsuppe klare-suppe bohneneintopf \
        gulaschsuppe würzpaste tacosoße salsa guacamolegewürz knoblauchsoße
        """),
    (.sweets, """
        keks lakritzschnecken lakritzschnecke riegel überraschungsei überraschungseier schokoladenei schokoladeneier ostereier \
        zuckereier lebkuchenherzen printen dominosteine zimtsterne vanillekipferl makronen kokosmakronen \
        spritzgebäck baiser waffelröllchen schokolinsen schokorosinen schokonüsse schokomandeln schokoherzen \
        katzenzungen nougat krokant karamell karamellbonbons toffee toffees fudge sahnebonbons fruchtgummis \
        brausepulver brausestäbchen traubenzucker pfefferminzpastillen kaubonbons zuckerstangen salzgebäck \
        käsegebäck laugencracker sesamstangen erdnusslocken pringles schokofrüchte liebesperlen esspapier \
        florentiner cantuccini amarettini russischbrot schokotafel schokoladentafel ritter-sport kinderschokolade \
        kinderriegel duplo hanuta snickers mars twix bounty kitkat smarties toffifee ferrero raffaello mon-chéri \
        after-eight merci celebrations haribo maoam mentos tictac pfefferminz pfefferminzbonbons fishermans \
        hustenbonbon lollipop lolly schaumzucker mäusespeck schleckmuscheln eiskonfekt weihnachtsmann schokonikolaus \
        baumkuchen stollenkonfekt magenbrot schokobrezeln waffelblätter prinzenrolle oreo leibniz kräcker tuc \
        salzletten käsebällchen gemüsechips linsenchips brotchips mikrowellenpopcorn edelnüsse nusskernmischung \
        trailmix fruchtriegel nussriegel dattelkonfekt fruchtschnitte osterhasen schokohasen
        """),
    (.drinks, """
        saft nektar bier wein sekt limo cola =rum =gin =pils altbier kölsch schwarzbier bockbier leichtbier cider \
        cidre most apfelmost bowle sangria hugo spritz wermut vermouth cognac weinbrand brandy tequila ouzo raki \
        sambuca amaretto limoncello portwein sherry eierlikör absinth calvados cachaca campari jägermeister \
        iso-drink bitter-lemon tonic kwas kokoswasser himbeersirup holunderblütensirup holundersirup \
        waldmeistersirup erdbeersirup zitronensirup kirschsirup pfefferminzsirup grenadine kaltgetränk \
        erfrischungsgetränk smoothiedrink mineralwässer heilwasser fanta sprite pepsi mezzo rhabarberschorle \
        johannisbeernektar cranberrysaft ingwershot =shot =shots fassbrause kinderpunsch punsch \
        feuerzangenbowle rosé chardonnay silvaner müller-thurgau grauburgunder weißburgunder spätburgunder \
        dornfelder merlot cabernet chianti lambrusco crémant cava sektflasche kristallweizen zwickel kellerbier \
        märzen =export guinness =ale =ipa craft-beer mischgetränk alkopops martini baileys kahlua kirschwasser \
        himbeergeist williams williamsbirne slivovitz korn doppelkorn aquavit mezcal
        """),
    (.drugstore, """
        zahnbürstenköpfe aufsteckbürsten interdentalbürsten deo fußcreme babycreme rasiercreme augencreme \
        körpercreme lotion abschminktücher reinigungsmilch kindermilch körperbutter sheabutter =watte gesichtswasser \
        duftwasser hustensaft badesalz babyöl körperöl hautöl haaröl massageöl duftöl haarwachs haarlack haarschaum \
        haarkur haarmaske haarbürste haarklammern haarspangen gesichtsmaske peeling serum concealer puder kajal \
        eyeliner rouge lipgloss nagelfeile nagelknipser pinzette wattebällchen mullbinden menstruationstasse \
        tabletten schmerzmittel kopfschmerztabletten hustenstiller hustentropfen nasentropfen augentropfen salbe \
        wundsalbe zinksalbe vaseline kamillenbad fußbad badebombe intimwaschlotion enthaarungscreme wachsstreifen \
        epilierer kontaktlinsen haftcreme gebissreiniger prothesenreiniger babypuder babybad stilleinlagen \
        inkontinenzeinlagen babyfläschchen babytee sagrotan ohrstöpsel wärmflasche verband verbandszeug kompressen \
        fiebersaft abführmittel durchfallmittel sodbrennen kalziumtabletten zinktabletten lutschpastillen \
        traubensilberkerze pinzetten hygienetücher haarband trockenshampoo blondierung anti-schuppen-shampoo \
        waschgel waschlotion waschlappen waschcreme gesichtsreiniger gesichtsöl reinigungsschaum feuchtigkeitscreme \
        aftersun selbstbräuner nagelhautentferner hornhauthobel hornhautraspel blasenpflaster munddusche \
        zungenreiniger zahnpastatabletten prothesenhaftcreme rasierhobel rasierseife deostick periodenunterwäsche \
        gleitgel ovulationstest babyshampoo babylotion babywaschlappen beißring =sauger trinklernbecher folgenahrung \
        anfangsmilch wund-und-heilsalbe desinfektionsspray desinfektion mundschutz ffp2-masken masken corona-test \
        selbsttest erste-hilfe-set mullkompressen =tape kinesiotape wärmepflaster hustenlöser halsspray nasendusche \
        meersalzspray kochsalzlösung elektrolyte iberogast baldrian johanniskraut melatonin omega-3 fischölkapseln \
        =zink =eisen calcium multivitamin zeckenzange läuseshampoo nissenkamm toilettentücher feuchtes-klopapier
        """),
    (.household, """
        reiniger frischhaltebeutel zipbeutel butterbrotpapier folie waschmaschinentabs waschtabs bügelwasser \
        wäschestärke wäscheduft wäschespray wäschesäckchen farbfangtücher fleckenspray fleckenteufel imprägnierspray \
        möbelpolitur schuhcreme schuhputzmittel lederpflege backofenspray essigessenz zitronensäure stahlwolle \
        topfreiniger scheuerschwamm staubtücher staubwedel mikrofasertuch mikrofasertücher bodentuch wischtücher \
        spültuch handfeger kehrblech schrubber abzieher klobürste wc-bürste wäscheleine wäschekorb kleiderbügel \
        mottenkugeln mottenpapier ameisenköder fliegenfänger mausefalle rattengift mückenstecker säcke einmachgläser \
        einmachgummis schraubgläser marmeladengläser brotdose brotdosen gefrierdosen vorratsdose frischhaltedose \
        trinkflasche thermoskanne messer schneidebrett dosenöffner flaschenöffner korkenzieher schäler sparschäler \
        reibe presse maschine besteck gabeln löffel teller tassen gläser sieb schneebesen pfannenwender kochlöffel \
        nudelholz backform backformen kuchenform ausstechformen holzspieße schaschlikspieße partyspieße \
        kaffeefiltertüten teefilter untersetzer tischdecke steckdosenleiste verlängerungskabel taschenlampe \
        glühlampe sicherungen panzertape paketband schnur bindfaden nägel schrauben dübel heißkleber nähgarn \
        nähnadeln sicherheitsnadeln grillschalen grillbesteck streichholz brennspiritus spiritus lampenöl motoröl \
        scheibenwischwasser frostschutz destilliertes-wasser silikonform eiswürfelform eiswürfelbeutel lunchbox \
        tiefkühldosen kühltasche kühlbox kühlakku kühlakkus -handschuhe kochtopf suppentopf bratpfanne grillpfanne \
        geschirrspültabletten reinigungstabletten entkalkungstabletten mopp wischer kehrset allzwecktücher \
        putzschwamm schmutzradierer zewa papierservietten tischtuch platzdeckchen maschinenpfleger \
        waschmaschinenreiniger rohrfrei abflussfrei chlor bleiche waschsoda kernseifenflocken gallseife \
        duftkerze duftkerzen duftstäbchen wc-duftspüler urinsteinlöser schimmelentferner grillreiniger ofenreiniger \
        edelstahlreiniger bodenwachs möbelpflege holzöl teppichreiniger polsterreiniger silberputztuch \
        müllbeutelrolle einwegteller plastikbecher einwegbesteck bratschlauch bratbeutel dauerbackfolie muffinpapier \
        cupcakeförmchen briketts kaminholz brennholz anzündwürfel grablicht grablichter lichterkette led-lampe \
        knopfzelle verlängerung mehrfachsteckdose gaffer schwerlasttape kabelbinder haken klebehaken schuhbänder \
        schnürsenkel schuhspray einlegesohlen wäschenetz bügelbrettbezug filterkartusche wespenfalle mottenfalle \
        fliegengitter ameisenfalle schneckenkorn unkrautvernichter einkaufskorb \
        streuer kocher kanne schüssel schüsseln kelle -thermometer toaster mixer
        """),
    (.pet, """
        futter leckerli streu tierfutter kaustangen kausticks katzenmilch katzenminze katzengras heukorb vogelsand \
        sittichstangen knabberstangen hundekuchen hundeshampoo flohhalsband zeckenhalsband flohmittel kratzpappe \
        napf hundeleine katzenklo =heu hundespielzeug ochsenziemer trockenfutter nassfutter whiskas sheba kitekat \
        pedigree frolic cesar hamsterstreu sittichfutter nagersnack teichfutter terrariumstreu katzentoilette \
        kratzbrett
        """),
    (.other, """
        tulpen narzissen osterglocken sonnenblumen chrysanthemen lilien gerbera hortensie hortensien orchideen \
        strauß pflanze pflanzen kaktus sukkulenten adventskranz weihnachtsbaum tannenbaum blumenzwiebeln blumensamen \
        grassamen rasensamen tomatenpflanze blumentopf kräutertopf buch bücher heft hefte hörbuch karte karten \
        postkarte postkarten kalender notizbuch notizblock ordner stifte bleistift bleistifte buntstifte filzstifte \
        textmarker kreide spitzer lineal klebezettel haftnotizen briefpapier geschenkband geschenktüte geschenkbox \
        schleifenband versandtasche pakettasche konfetti luftschlangen girlande wunderkerzen feuerwerk knallfrösche \
        puzzle kartenspiel malbuch knete kuscheltier schwimmbrille strumpfhose strumpfhosen unterwäsche mütze \
        zigarette tabak drehtabak blättchen zigarettenpapier filterhülsen feuerzeugbenzin prepaidkarte guthabenkarte \
        fahrkarte lottoschein druckerpatrone druckerpatronen speicherkarte =schere bastelschere =handschuhe \
        anzuchterde alpenveilchen weihnachtsstern christbaum usambaraveilchen petunien geranien stiefmütterchen \
        primeln krokusse hyazinthen kerzenständer bilderrahmen wochenzeitung programmheft fernsehzeitung \
        kreuzworträtsel sudoku comic comics romanheft schreibblock malblock hefter schnellhefter locher tacker \
        heftklammern büroklammern radierer wasserfarben fingerfarben wachsmalstifte wachsmaler kleberolle pinsel \
        glitzer tonpapier krepppapier bastelpapier trauerkarte einladungskarten partyhüte luftpolsterfolie \
        versandkarton paketmarken umschlag briefumschlag sticker sammelkarten lego playmobil seifenblasen \
        wasserpistole springseil =ball schirm sonnenbrille einkaufschip geschenkkarte paysafecard rubbellos \
        feinstrumpfhose shapewear t-shirt unterhemd hausschuhe badelatschen
        """),
]

/// Enden, die über die Abteilung nichts sagen: Schmerz- oder Kaffeekapseln, Butter- oder Handcreme.
let ambiguousEndings = """
    kapseln pads creme nüsse sirup waffeln spray pulver drink früchte gebäck snacks beutel rolle papier brause \
    gummi tücher rohr mischung mix platten blätter stangen würfel ringe spieße tropfen kraut becher tabs schalen förmchen dosen box tasche watte schlauch karton
    """
