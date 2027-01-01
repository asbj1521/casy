import { Link } from "react-router-dom";

import { APP_LABEL, APP_NAME } from "@/i18n/brand";
import LegalPage, { ContactEmail, Term, type LegalCopy } from "@/components/LegalPage";
import { useLang } from "@/i18n/lang";

/**
 * The public privacy policy. Google links to it from the consent screen, so
 * it must describe what the code actually does; update it whenever what is
 * stored or who can see it changes. Both languages say the same thing: change
 * one and you change the other. /privacy?lang=en always opens the English one.
 */

const mail = <ContactEmail />;

const googlePolicyLink = (label: string) => (
  <a
    href="https://developers.google.com/terms/api-services-user-data-policy"
    className="font-medium text-foreground underline underline-offset-2"
  >
    {label}
  </a>
);

const da: LegalCopy = {
  title: "Privatlivspolitik",
  updated: "Senest opdateret 1. januar 2027",
  sections: [
    {
      title: "Kort fortalt",
      body: (
        <p>
          {APP_NAME} hjælper en gruppe med at finde et tidspunkt, der passer alle. For at gøre det
          gemmer vi kun, hvornår du er optaget: aldrig titler, steder, noter eller gæster i dine
          aftaler. I iPhone-appen kan du selv se dem i din kalender, men de bliver på telefonen. Vi
          skriver kun i din kalender, når du beder om det: så lægger den aftaler, din gruppe er
          blevet enige om, i den kalender, du har valgt som primær. Alle med en konto kan søge efter
          dit navn og se dit navn og billede, medmindre du slår det fra, men kun dine venner kan se,
          hvornår du er optaget. I en gruppe tæller din kalender med for alle, også dem, der ikke er
          dine venner, men uden dit navn (se Det kan dine grupper og venner se). Dine data bliver
          ikke solgt, ikke brugt til reklamer og ikke delt med nogen uden for tjenesten. Med dit ja
          kan AI'en læse navnene på dine kalendere og, i iPhone-appen, titlerne på dine aftaler: de
          sendes til Anthropic, men gemmes ikke hos os (se AI). Vi gemmer kun, hvornår dine vigtige
          aftaler starter, og hvor vigtige de er, så datoer kan rangeres for din gruppe, og vores
          gæt på, hvor meget dine heldagsaftaler fylder, begge dele uden titel.
        </p>
      ),
    },
    {
      title: "Det gemmer vi",
      body: (
        <>
          <ul className="list-disc space-y-2 pl-5">
            <li>
              <Term>Din konto:</Term> din e-mailadresse og dit navn, hvis du logger ind med Google
              eller Apple, eller et navn, du selv vælger, når du opretter dig eller på din profil.
              Skjuler du din e-mail, når du logger ind med Apple, får vi kun den adresse, Apple
              videresender fra. Logger du ind med din e-mail og ikke har valgt et navn, bruger vi
              delen af din e-mailadresse før @. Og det sprog, du bruger appen på, så e-mails fra os
              kommer på det sprog. Vi gemmer også, hvornår vi fortalte dig, at andre kan finde dig
              på dit navn: først fra da af kan folk, du ikke kender, det. Og om du har slået det
              fra.
            </li>
            <li>
              <Term>Dit profilbillede:</Term> hvis du vælger et. Det gøres til et lille kvadrat på
              din telefon, før det sendes, og det, et kamera gemmer i et billede, som hvor det er
              taget, kommer ikke med. Dine grupper, dine venner og alle, der søger efter dit navn,
              kan se det. Det gemmes, til du skifter det eller fjerner det, og slettes med din
              konto.
            </li>
            <li>
              <Term>Gruppebilleder:</Term> et billede, et medlem har valgt til en gruppe, lavet på
              samme måde, og hvem der valgte det. Alle i gruppen kan se det og skifte eller fjerne
              det. Det slettes med gruppen.
            </li>
            <li>
              <Term>Forbundne kalendere:</Term> hvilke konti du har forbundet (for eksempel
              e-mailadressen på en Google-konto), navnene på deres kalendere og et navn, du selv
              giver en af dem, den kategori og prioritet, du giver hver af dem (arbejde, skole,
              privat, andet eller et navn, du selv finder på, som kun du ser; ledig, kan springes
              over, normal, spring aldrig over), om den tæller med, hvilken der er din primære
              kalender, og om vi må tilføje aftaler automatisk. Hvis du vælger en anden prioritet
              for et tidsrum, gemmer vi kalenderen, start, slut og prioritet, til du nulstiller
              valget eller fjerner kalenderen.
            </li>
            <li>
              <Term>Optagede tidsrum:</Term> start og slut på hvert tidsrum, hvor du er optaget, for
              cirka de næste tolv måneder. Aftaler, der overlapper, bliver slået sammen til ét
              tidsrum. Titler, beskrivelser, steder og deltagere bliver aldrig gemt. Google og
              Microsoft bliver aldrig spurgt om dem. Apple og kalenderlinks sender altid hele
              aftaler, så de oplysninger fjernes, før noget gemmes. I iPhone-appen viser vi dine
              egne aftalers titler, steder og noter i din kalender, læst direkte fra telefonen. Kun
              tidspunkterne forlader telefonen.
            </li>
            <li>
              <Term>Grupper:</Term> navnet på hver gruppe, du er med i, den korte beskrivelse af,
              hvad gruppen er til, hvis nogen har skrevet en, hvem der ellers er med, hvem der
              lavede den, og de invitationslinks, der er lavet til den. Har en ven føjet dig til
              gruppen, gemmer vi hvem. Forlader du en gruppe, husker vi det, så dine venner ikke kan
              føje dig til den igen uden at spørge. Invitationslinks gemmes som et fingeraftryk, der
              ikke kan laves om til et link, der virker. Invitationer til grupper: hvem der
              inviterede hvem, og om invitationen stadig er åben eller blev afslået. Slår du en
              e-mailadresse op for at invitere nogen, noterer vi kun, at du gjorde det, så der kan
              sættes en grænse for, hvor mange du kan slå op om dagen. Adressen gemmes ikke. Den,
              der har et invitationslink, kan uden at logge ind se gruppens navn og beskrivelse,
              hvor mange der er med, navnet på den, der lavede linket, og gruppens billede eller,
              uden et, billedet af den, der lavede linket.
            </li>
            <li>
              <Term>Venner:</Term> hvem dine venner er, og siden hvornår. Venneanmodninger: hvem der
              har spurgt hvem, hvornår, om der er svaret, om den er trukket tilbage, og den gruppe,
              den gælder, hvis der er en. Hvem du har været i en gruppe med eller været venner med
              gennem et link, så I kan finde hinanden igen, også når gruppen er væk, indtil en af
              jer fjerner den anden. For et venskabslink, om et ja til det gør jer til venner med
              det samme, og om nogen har brugt det til det. Den, der har et venskabslink, kan uden
              at logge ind se navnet og billedet på den, der lavede det. Når du søger efter nogen,
              gemmer vi kun, hvor mange gange du har søgt den dag, så der kan sættes en grænse. Hvad
              du søgte efter, gemmer vi ikke.
            </li>
            <li>
              <Term>Foreslåede aftaler:</Term> aftaler foreslået i dine grupper: hvilken slags
              aftale det er, de datoer, der er tilbudt, hvem der foreslog den, et sted og en note,
              hvis den, der foreslog den, har skrevet dem, og hvad hver enkelt har svaret på hver
              dato: kan, kan men helst ikke, eller kan ikke. Har den, der foreslog den, sagt ja til
              AI'en, også hvad AI'en forventer, at aftalen indebærer (se AI). For en aftale, der
              gentages hver uge, gemmer vi for hver af de næste uger, hvem der ikke kan, og om ugen
              er aflyst, ud fra jeres kalendere; det slettes, når ugen er gået.
            </li>
            <li>
              <Term>Hvorfor du ikke kan:</Term> siger du i appen, hvorfor du ikke kan en aftale,
              gemmer vi grunden (for eksempel arbejde eller skole) og, hvis du selv har skrevet
              eller sagt den, en kort linje, som du har set og sendt. Kun den, der foreslog aftalen,
              kan se det. Du kan fjerne det igen på aftalen eller under Dine data, og det slettes
              sammen med aftalen.
            </li>
            <li>
              <Term>Aftaler i din kalender:</Term> hvilke aftaler vi har lagt i din primære
              kalender, så den kan fjerne dem igen, hvis en aftale bliver aflyst.
            </li>
            <li>
              <Term>Det, du selv har tilføjet:</Term> tider, hvor du er væk eller optaget, som ikke
              står i en kalender, og som du har skrevet eller sagt til os: en kort overskrift,
              hvornår det starter og slutter, om du er væk eller optaget, og den kategori og
              prioritet, du har givet det. Den sætning, du skrev eller sagde, gemmes ikke (se AI).
              Lægger du det i en kalender på telefonen i stedet, gemmer vi intet: det står kun der.
              Dine venner kan se, at du ikke kan i de tidsrum, men aldrig overskriften.
            </li>
            <li>
              <Term>Genveje:</Term> planer, du har gemt for at planlægge dem igen med et tryk:
              navnet, tidspunkterne, dagene, længden, stedet, noten og svarfristen, og et billede,
              hvis du vælger et, lavet som dit profilbillede. Kun du kan se dem, og de gemmes, til
              du sletter dem.
            </li>
            <li>
              <Term>Dine regler:</Term> de regler, du har sat for din tid i appen, som &quot;ikke
              før kl. 10 i weekenden&quot; eller &quot;højst to aftaler om ugen&quot;, og om hver er
              &quot;aldrig&quot;, &quot;helst ikke&quot; eller &quot;helst&quot;. En regel kan
              handle om en af dine grupper eller en person i dem; det ser kun du. Dine venner kan
              se, at du ikke kan i de tidsrum, reglerne giver, men aldrig selve reglerne, og siger
              du &quot;helst&quot;, tæller det med i rækkefølgen af datoerne, uden at nogen kan se,
              hvis ønske det er. Det samme gælder de tider, du har sagt, du kan trods din kalender,
              som &quot;fredage i november fra kl. 17&quot;: i dem tæller din kalender ikke med i
              dine gruppers søgninger. En regel kan også udfylde en aftale for dig, når du
              planlægger, som &quot;fodbold er altid to timer på banen&quot;: det sker på din
              telefon, og ingen kan se, at det var en regel. De gemmes, til du ændrer eller sletter
              dem. Spørger en regel til, hvem der kommer, holder vi den op mod svarene på de
              aftaler, du er inviteret til, og siger det kun til dig, hvis den ikke passer længere.
            </li>
            <li>
              <Term>Perioder i dine regler:</Term> noget, der ikke står i en kalender, og som dine
              regler kan spørge til, som &quot;jeg har børnene&quot; i lige uger eller
              &quot;eksamen&quot; fra den 10. til den 20. januar: navnet, du giver den, og dagene.
              Den kan handle om din familie eller dit helbred, hvis du skriver det. Det bestemmer
              du, og at du gemmer den, er dit ja til, at vi har den. Kun du kan se den; dine venner
              ser højst, at du ikke kan. Vi sletter dage, der er gået, og hele perioden, når dens
              dage er gået, og ingen af dine regler bruger den. Du kan slette den når som helst i
              Dine regler.
            </li>
            <li>
              <Term>Tider til dine regler:</Term> spørger en regel til noget bestemt i din kalender,
              som &quot;dagen efter en nattevagt&quot;, finder din telefon det blandt dine egne
              aftaler og sender os kun, hvornår det er, aldrig titlen. Reglen selv siger, hvad der
              søges efter, så sammen kan de vise, hvornår du for eksempel har nattevagt eller er til
              læge. Kun du kan se dem; andre ser højst, at du ikke kan. De erstattes, hver gang
              telefonen sender dem, og slettes, når du sletter reglen, når du trækker dit ja til AI
              tilbage, når du sletter din konto, og 30 dage efter, at de sidst blev sendt.
            </li>
            <li>
              <Term>Svar til dine regler:</Term> spørger en regel om noget, kun du ved, som
              &quot;har du fået løn?&quot;, gemmer vi dit ja eller nej for den dato, du svarer om.
              Kun du kan se det. Vi sletter det 30 dage efter datoen, når aftalen slettes, og når du
              sletter din konto. Har du en regel, der spørger, eller som du vil have besked af,
              holder vi den en gang om dagen op mod de aftaler, du skal til, og siger det kun til
              dig.
            </li>
            <li>
              <Term>Regler, der finder en dag:</Term> beder du os finde en dag, når du ikke har haft
              en aftale med en gruppe længe, ser vi en gang om dagen, hvornår I sidst havde en
              aftale i appen. Er der gået for lang tid, finder vi en dag, hvor alle i gruppen ser
              ledige ud, og sender kun dig en notifikation. De andre får intet at vide, og intet
              bliver sendt til dem, før du selv gør det. Vi gemmer, hvornår du sidst fik besked om
              gruppen, så du ikke får den for tit. Det slettes efter et år, når du forlader gruppen,
              og når du sletter din konto.
            </li>
            <li>
              <Term>Blind date:</Term> om søndagen ser vi efter en dag i de næste to uger, hvor de
              fleste i en gruppe er ledige, og spørger dem, der kan, om de er på. Vi gemmer, hvem
              der er spurgt, og dit svar. Svaret er krypteret, ligger uden tidspunkt og læses kun af
              vores server, når den tæller op. Ingen i gruppen får det at vide, og de kan heller
              ikke se, om du har svaret. Er mindst to af jer på, bliver det til en aftale mellem
              jer, og de andre, der er spurgt, får at vide, hvor mange der er på, men ikke hvem.
              Ellers hører ingen mere om det. Alle svar slettes, så snart det er afgjort, og
              spørgsmålet senest dagen efter datoen. Vi husker også, hvor mange gange i træk du ikke
              har svaret, så vi kan holde op med at sende notifikationer om det. Det slettes, når du
              forlader gruppen eller sletter din konto. Du kan slå Blind date fra for hver gruppe.
            </li>
            <li>
              <Term>Flere med til en aftale:</Term> er datoen sat, kan dem, der er med, spørge andre
              i gruppen, om de også er med. Vi gemmer, hvem der er spurgt, af hvem og hvornår, og om
              de sagde nej. Den, der bliver spurgt, ser aftalen, og hvem der er med. Dem, der er
              med, ser, hvem der er spurgt, og hvem der sagde nej. Det slettes sammen med aftalen,
              og når den, der er spurgt, forlader gruppen eller sletter sin konto.
            </li>
            <li>
              <Term>Noget andet på samme tid:</Term> en gang i timen ser vi, om der er kommet noget
              nyt i din kalender på samme tid som en aftale, du er med til. Til det gemmer vi,
              hvornår i løbet af aftalen du var optaget, da datoen blev sat. Kun tiderne, aldrig
              hvad det er. Er der kommet noget nyt, får kun du en notifikation, og kun én gang for
              hver aftale. Det slettes, når aftalen er slut, og når du sletter din konto.
            </li>
            <li>
              <Term>Regler, der har dit ja klar:</Term> beder du os sige ja for dig, når en gruppe
              eller en bestemt person foreslår datoer, gør vi dit ja klar til de datoer, din
              kalender er fri på. Det bliver først sendt, når du trykker Send, og de andre kan ikke
              se, at du har reglen.
            </li>
            <li>
              <Term>Din by til vejret:</Term> spørger en af dine regler til vejret, som &quot;ikke i
              regnvejr&quot;, vælger du en by fra en liste. Vi gemmer kun byen, aldrig en adresse,
              og kun du kan se den. Vi henter byens vejrudsigt hos MET Norway, Norges meteorologiske
              institut, og siger hverken, hvem der spørger, eller hvorfor. Vi holder dine regler op
              mod udsigten, når nogen finder en dato, og en gang om dagen op mod de aftaler, du skal
              til, og siger det kun til dig. Du kan altid vælge en anden by, og den slettes med din
              konto.
            </li>
            <li>
              <Term>Din by og hvordan du kommer rundt:</Term> spørger en af dine regler til, hvor
              lang tid der er derhen, som &quot;over 40 minutter væk kun i weekenden&quot;, vælger
              du din by og bil, bus og tog eller cykel. Vi gemmer kun de to valg, og kun du kan se
              dem. Når nogen planlægger noget med dig, spørger vi Apples kort, hvor lang tid der er
              fra midten af din by til stedet. Apple får kun stedet, byens midtpunkt og måden at
              komme frem på, aldrig hvem der planlægger, hvem det er med, eller hvis regel det er.
              Svaret gemmes i 7 dage under en kode, som hverken stedet eller byen kan læses ud af,
              og ingen får det at se. Du kan altid vælge om, og valgene slettes med din konto.
            </li>
            <li>
              <Term>Ugen for din vinterferie:</Term> spørger en af dine regler til vinterferien
              eller alle skoleferier, vælger du ugen, oftest uge 7 eller 8. Vi gemmer kun ugen, og
              kun du kan se den. Skoleferierne regner vi selv ud og spørger ingen om. Du kan altid
              vælge den anden uge, og den slettes med din konto.
            </li>
            <li>
              <Term>Dit ja til AI:</Term> om du har sagt ja til AI'en, hvornår, og hvilken version
              af teksten (se AI). Mærkater, som AI&apos;en laver af dine aftaler, gemmes kun på din
              telefon. Hvornår dine vigtige aftaler starter og hvor vigtige de er, uden titel,
              gemmes hos os, så datoer kan rangeres for din gruppe. Det gør også vores gæt på, hvor
              meget en heldagsaftale fylder (se AI).
            </li>
            <li>
              <Term>Rapporter og blokeringer:</Term> rapporterer du noget, gemmer vi, hvad det
              drejer sig om (en gruppe, en aftale eller et medlem), grunden, din note og en kopi af
              den tekst, du rapporterede, som den stod hos os. Den, du rapporterer, får ikke at
              vide, at det var dig. Blokerer du nogen, gemmer vi hvem og hvornår, så deres
              invitationer og venneanmodninger ikke når dig, og ingen af jer finder den anden, når I
              søger.
            </li>
            <li>
              <Term>Adgangsoplysninger:</Term> det, der skal til for at holde dine kalendere
              opdateret: adgangsnøgler fra Google eller Microsoft, en app-specifik adgangskode til
              din Apple-konto eller et kalenderlink, og logger du ind med Apple, en nøgle fra Apple,
              som kun bruges til at afbryde dit Apple-login, når du sletter din konto. De krypteres,
              før de gemmes, og nøglen opbevares adskilt fra databasen.
            </li>
            <li>
              <Term>Notifikationer:</Term> slår du notifikationer til i iPhone-appen, gemmer vi
              telefonens nøgle fra Apple, som beskederne sendes til, det sprog de skrives på, og de
              slags beskeder, du har slået fra. Beskeden selv gemmes ikke, når den er sendt. Den kan
              nævne navnene på en aftale, en gruppe og den, der foreslog noget, vil være venner
              eller føjede dig til en gruppe, og den sendes gennem Apples notifikationstjeneste. Har
              du forbundet telefonens kalendere, gemmer vi også telefonens nøgle sammen med dem,
              selv om du ikke har slået notifikationer til. Med den kan vi kun vække appen, så den
              sender dine optagede tidsrum: det vises ikke på telefonen.
            </li>
          </ul>
          <p className="mt-3">
            Inviterer du venner fra dine kontakter i iPhone-appen, ser vi kun de personer, du
            vælger, og kun på telefonen: beskeden med invitationen sendes fra din egen telefon, og
            vi gemmer hverken navne, numre eller e-mails fra dine kontakter.
          </p>
          <p className="mt-3">
            Er du logget ind, kan du se alt dette om dig selv og hente en kopi under{" "}
            <Link to="/profile/data" className="underline underline-offset-2">
              Profil, Dine data
            </Link>
            .
          </p>
        </>
      ),
    },
    {
      title: "Sådan bruges det",
      body: (
        <>
          <p>
            Optagede tidsrum bruges kun til at vise dig og dine venner, hvornår I er ledige, og til
            at finde tidspunkter, der passer dig og dem, du er i gruppe med. Vi opdaterer dem cirka
            en gang i timen, og igen, når nogen i en af dine grupper eller en ven planlægger med dig
            eller ser jeres kalendere sammen, så de passer. Telefonens kalendere sender iPhone-appen
            selv, når du åbner den, når kalenderne ændrer sig, mens den er åben, og ind imellem i
            baggrunden, når iPhonen tillader det. Er de ikke friske, når nogen planlægger med dig,
            vækker vi appen, så den sender dem igen, og er de mere end to dage gamle, beder vi dig
            åbne den, hvis du har slået notifikationer til. Til det får telefonen sin egen nøgle,
            som kun kan opdatere telefonens optagede tidsrum.
          </p>
          <p>
            Har du valgt en primær kalender, bruger vi din adgang til den til at lægge aftaler, I er
            blevet enige om, i den: når du trykker Tilføj til min kalender, eller af sig selv, hvis
            du har slået Tilføj automatisk til. Aftalen får aftalens navn, gruppens navn og navnene
            på de andre, der er med. Bliver aftalen aflyst, fjerner vi den igen. Vi ændrer eller
            sletter aldrig andre aftaler i din kalender. Indtil videre kan det lade sig gøre med
            Apple-kalendere og med kalenderne på din telefon i iPhone-appen. Dem lægger appen selv
            aftalerne i, når den er åben eller arbejder i baggrunden, og hver aftale får et link
            tilbage til aftalen i appen.
          </p>
          <p>
            Når du vælger en adgangskode, eller logger ind med en, tjekker din browser eller appen
            den mod Have I Been Pwned, en offentlig liste over adgangskoder fra kendte datalæk, så
            en adgangskode, der er let at gætte, bliver opdaget. Kun de første 5 tegn af en
            hashværdi af adgangskoden bliver sendt, og selve adgangskoden forlader aldrig din enhed.
          </p>
          <p>
            Vores brug og overførsel af oplysninger fra Googles API&apos;er følger{" "}
            {googlePolicyLink("Google API Services User Data Policy")}, herunder kravene om
            begrænset brug (Limited Use).
          </p>
        </>
      ),
    },
    {
      id: "ai",
      title: "AI",
      body: (
        <>
          <p>
            Vores AI er Claude, en AI-model fra Anthropic. Intet sendes til Anthropic, før du har
            sagt ja til AI'en. Vi spørger på Min kalender og første gang, du bruger en af
            AI-knapperne. Du kan bruge appen uden, og du kan altid ændre dit svar under Profil, Dine
            data.
          </p>

          <p>
            <Term>Det, du selv skriver eller siger.</Term> Vælger du Planlæg med AI, sendes det, du
            skriver eller siger om aftalen, til Anthropic. Med det følger dagens dato, de måneder,
            der kan planlægges i, og det sprog, du bruger appen på. Når du tilføjer detaljer, følger
            også det, du skrev før, og de indstillinger, aftalen har nu. Intet andet: ikke dine
            kalendere, ikke hvornår nogen er optaget, og ikke navnene på din gruppe eller dens
            medlemmer. Nævner du selv et navn, sendes det, som du skrev det, og vi finder personen i
            gruppen på din enhed. Anthropic svarer med indstillinger til aftalen, som du ser og kan
            rette, før noget bliver sendt til gruppen.
          </p>
          <p>
            <Term>Tilføj til kalender.</Term> Bruger du Tilføj til kalender, sendes det, du skriver
            eller siger om, hvornår du er væk eller optaget, til Anthropic. Med det følger dagens
            dato og det sprog, du bruger appen på, og når du tilføjer detaljer, også det, du skrev
            før, og det, du ser på skærmen. Har du bedt os huske, hvad noget skal hedde, sendes de
            navne også med. Intet andet: ikke navnene på dine kalendere og ikke, hvad der står i
            dem. Nævner du selv en kalender, et sted eller en person, sendes det, som du skrev det,
            og appen finder selv kalenderen på din telefon. Anthropic svarer med tider og et gæt på
            kategori og prioritet, som du ser og kan rette, før noget bliver gemt. Det, du beder os
            huske, gemmes kun på din telefon, og du kan slette det samme sted. Først når du trykker
            Gem, gemmer vi tiderne (se Det gemmer vi), og aldrig den sætning, du skrev eller sagde.
            AI&apos;en læser intet fra din kalender for at gøre det.
          </p>
          <p>
            <Term>Dine regler med egne ord.</Term> Skriver eller siger du dine regler i appen,
            sendes det til Anthropic sammen med dagens dato og det sprog, du bruger appen på, og når
            du tilføjer detaljer, også det, du skrev før, og de forslag, du ser på skærmen, perioder
            som &quot;jeg har børnene&quot; med. Nævner du selv helbred, er det altså med. Intet
            andet: ikke de regler og perioder, du har i forvejen, ikke dine kalendere og ikke
            navnene på dine grupper og dem, du er i gruppe med: nævner du selv et navn, finder vi
            gruppen eller personen bagefter, hos os. Anthropic svarer med forslag til regler, som du
            ser og kan rette. Først når du trykker Gem, gemmer vi reglerne og perioderne (se Det
            gemmer vi), og aldrig det, du skrev eller sagde.
          </p>
          <p>
            <Term>Hvorfor du ikke kan.</Term> Skriver eller siger du i appen, hvorfor du ikke kan en
            aftale, sendes det til Anthropic sammen med dagens dato og det sprog, du bruger appen
            på. Intet andet: ikke aftalen, ikke datoerne og ikke navne. Anthropic svarer med en kort
            linje og nogle gange et forslag til en regel for din tid. Du ser begge dele først:
            linjen sendes kun, når du trykker Send, og reglen gemmes kun, hvis du slår den til. Den,
            der foreslog aftalen, ser kun linjen, aldrig det, du skrev eller sagde, og aldrig
            reglen. Vælger du i stedet en af de færdige grunde, bruges AI&apos;en ikke.
          </p>
          <p>
            Foreslår du en aftale, beder vi også Anthropic om at vurdere, hvad den typisk indebærer
            for dem, der kommer: en sen aften, alkohol, en lang rejse eller hård træning, hvor
            krævende den er, og om den er udendørs. Med det sendes aftalens navn, sted og note, som
            du skrev dem, og hvornår på dagen den er, og hvor længe den varer: ikke datoerne, ikke
            dine kalendere og ikke gruppen. Vurderingen gemmes med aftalen, så vi kan advare de
            inviterede, hvis en dato ville gå ud over noget vigtigt for dem, og den slettes sammen
            med aftalen.
          </p>
          <p>
            <Term>Regler om, hvad I skal.</Term> Spørger en regel til selve planen, som &quot;middag
            kun i weekenden&quot; eller &quot;kun hvis det er gratis&quot;, beder vi Anthropic om at
            læse planen, når nogen i en af reglens grupper planlægger. Det gælder også, mens planen
            bliver lavet, og når datoen kommer tæt på. Vi sender planens navn, sted og note, om det
            er et møde eller en rejse, og det, reglen spørger om: en slags fra en fast liste eller
            de ord, der står i reglen. Aldrig hvis regel det er, hvad den gør, datoerne eller nogens
            kalender. Anthropic svarer ja, nej eller ved ikke. Det kræver ja til AI fra den, der
            planlægger, og ord fra en regel sendes kun med ja fra den, der har skrevet den. Vi
            gemmer svaret i 30 dage under en kode, som hverken planen eller reglen kan læses ud af.
            Spørger en regel til, hvor lang tid der er derhen, sender vi kun planens navn og sted,
            og Anthropic svarer med stedets fulde navn, som vi slår op på Apples kort.
          </p>

          <p>
            <Term>AI'en læser i din kalender.</Term> Med dit ja sendes også:
          </p>
          <ul className="list-disc space-y-2 pl-5">
            <li>
              navnene på dine kalendere, uden e-mailadresser og links, og hvilken slags konto de
              ligger i, når en kalender ingen kategori har, så vi kan gætte den (arbejde, skole,
              privat eller andet). I iPhone-appen følger også et par af kalenderens aftaletitler
              med. Vi gemmer kun kategorien, markeret som gættet, til du selv vælger en. En
              kategori, du selv har valgt eller fjernet, bliver aldrig ændret;
            </li>
            <li>
              i iPhone-appen titlerne på dine aftaler, læst på telefonen, sammen med kalenderens
              navn, om aftalen varer hele dagen, hvornår på dagen den plejer at starte, hvor længe
              den varer og hvor ofte den kommer igen. AI&apos;en vurderer, hvad aftalen er, hvor
              vigtig den er, hvad den ikke skal ligge lige efter, for eksempel at en eksamen er
              vigtig, og hvor meget af dagen en heldagsaftale fylder. Skriver du, at en vurdering er
              forkert, følger din forklaring med, og dine tidligere rettelser (aftalens titel,
              kalenderens navn, din forklaring og den nye vurdering) følger med de næste gange;
            </li>
            <li>
              i iPhone-appen, for de aftaler, AI&apos;en har vurderet som et fly eller en rejse:
              titlen, stedet, kalenderens navn og om aftalen varer hele dagen. AI&apos;en svarer, om
              det er et fly, et tog eller en bus, og mellem hvilke byer. Telefonen parrer turen ud
              med turen hjem og spørger dig om hver rejse, den finder, og om det, den ikke kan
              parre, for eksempel et fly ud uden et fly hjem. En rejse tæller først med, når du har
              sagt ja til den. Byerne og rejserne gemmes kun på din telefon;
            </li>
            <li>
              i iPhone-appen, for hver af dine vigtige aftaler: hvornår den starter, hvor vigtig den
              er, hvad du ikke skal gøre aftenen før, og hvor mange dage den kræver forberedelse.
              Uden titel, art eller begrundelse. Det gemmes hos os, så datoer i en afstemning kan
              rangeres for hele din gruppe;
            </li>
            <li>
              i iPhone-appen, for hver af dine heldagsaftaler: vores gæt på, hvor meget den fylder
              (ingenting, kun dagtimerne, hele dagen, eller at vi er i tvivl). Uden titel, art eller
              begrundelse. Det gemmes hos os sammen med tidsrummet, så du kan få foreslået
              tidspunkter, hvor du alligevel har tid. Du kan altid rette gættet på aftalen, og så
              gælder dit eget valg. Svarer du nej til en dato på en aftale, vi er i tvivl om, gemmer
              vi den som optaget.
            </li>
          </ul>
          <p className="mt-3">
            Aldrig noter, gæster eller datoer, steder kun for fly, tog og busser, og intet om de
            andre i dine grupper. Titler på aftaler kan afsløre private ting, for eksempel om
            helbred. Vi beder AI&apos;en om aldrig at gætte på helbred, men titlen sendes, som du
            har skrevet den. Derfor er ja frivilligt, og appen virker også uden. Grundlaget er dit
            samtykke, og du kan trække det tilbage når som helst; det ændrer ikke det, der allerede
            er sket.
          </p>
          <p>
            Vurderingerne (mærkaterne) gemmes kun på din telefon, aldrig hos os. Vi bruger dem til
            at advare dig, når en dato ligger lige før noget vigtigt, for eksempel en eksamen, og
            til at finde det, dine egne regler spørger til (se Det gemmer vi). Det samme gælder
            rejserne og det, du har svaret om dem. Trækker du dit ja tilbage, slettes mærkaterne,
            rejserne og dine rettelser på telefonen med det samme. De slettes også, når du logger ud
            eller sletter appen, og de kommer ikke med i den kopi, du kan hente. Under Dine data kan
            du se, hvor mange mærkater telefonen har. Vi gemmer, at du har sagt ja, hvornår, og
            hvilken version af denne tekst du sagde ja til. Får AI'en lov til mere med din kalender,
            spørger vi dig igen.
          </p>
          <p>
            Det, der deles om dine vigtige aftaler, erstattes, hver gang appen sender det, så det,
            telefonen ikke længere nævner, forsvinder med det samme. Det slettes, når du trækker dit
            ja tilbage, når du sletter din konto, og 30 dage efter, at det sidst blev sendt. Vi
            bruger det kun til at give datoerne i en afstemning en score ud fra gruppens vigtige
            aftaler. De andre i gruppen ser kun scoren for hver dato, aldrig hvem eller hvad der
            påvirkede den; i en lille gruppe kan en lav score dog pege på en af dem.
          </p>
          <p>
            Vores gæt på en heldagsaftale følger tidsrummet og erstattes, hver gang telefonen sender
            dine kalendere. Det slettes, når du trækker dit ja tilbage, og heldagsaftalen tæller så
            som optaget igen, medmindre du selv har valgt andet.
          </p>
          <p>
            <Term>Hos Anthropic og hos os.</Term> Anthropic bruger ikke det, vi sender, til at træne
            sine modeller, og sletter det normalt inden for 30 dage. Anthropic ligger i USA, så det
            bliver behandlet uden for EU. Vi gemmer ikke selv teksten, titlerne eller svarene,
            bortset fra det, du selv gemmer eller sender. Vi noterer kun, at et svar blev hentet,
            til hvem og til hvad (for eksempel Planlæg med AI), og hvor stort det var, så der kan
            sættes en grænse for, hvor mange svar hver person henter om dagen. Notatet slettes efter
            30 dage, eller når du sletter din konto, og du kan se dit antal under Dine data.
          </p>
          <p>
            Trykker du på Tal, er det din browser, der gør din tale til tekst: Chrome sender lyden
            til Google, Edge til Microsoft, og Safari til Apple eller gør det på din enhed. I Appen
            til iPhone er det Apples talegenkendelse, som kører på din telefon, hvor den kan, og
            ellers hos Apple. Vi får kun teksten. Vil du ikke det, kan du skrive i stedet.
          </p>
        </>
      ),
    },
    {
      title: "Det kan dine grupper og venner se",
      body: (
        <>
          <p>
            Alle med en konto kan søge efter dit navn og se dit navn, dit billede og hvor mange
            venner I har til fælles, så folk, der kender hinanden, kan finde hinanden. Du kan slå
            det fra under Indstillinger. Så kan kun folk, du kender, finde dig og spørge, om I skal
            være venner: dine venner og dem, du er eller har været i en gruppe med. En søgning skal
            være på mindst tre bogstaver eller et helt navn på to og viser højst ti personer. Den
            viser aldrig, hvem dine venner er, eller hvornår du er optaget. Har du ikke valgt et
            navn, og fulgte der ikke et med dit login, kan ingen finde dig ved at søge. Har en af
            jer blokeret den anden, finder I ikke hinanden. Havde du en konto, før det kom til, kan
            folk, du ikke kender, først finde dig, når vi har fortalt dig om det i appen eller på
            hjemmesiden.
          </p>
          <p>
            Kun dine venner kan se, hvornår du er optaget. I er venner, når den ene har spurgt, og
            den anden har sagt ja, eller når den ene har sendt et venskabslink, og den anden har
            sagt ja på linkets side. Kun den første, der siger ja sådan, bliver ven med det samme.
            Andre, der får linket, skal spørge. Det gælder altid begge veje: I ser det samme om
            hinanden. Siger du nej, får den, der spurgte, det ikke at vide, men kan spørge igen
            efter 30 dage. En anmodning, du selv har sendt, kan du trække tilbage, indtil der er
            sagt ja. I kan begge stoppe når som helst under Venner, og så ser ingen af jer, hvornår
            den anden er optaget, fra da af. Det samme sker, når en af jer blokerer den anden.
          </p>
          <p>
            Man bliver ikke venner af at være i en gruppe sammen. Den ene undtagelse er dem, der
            allerede var i en gruppe sammen, da venner kom til i appen: de kunne se, hvornår
            hinanden var optaget, i forvejen, og blev venner dengang. Du kan fjerne dem under Venner
            som alle andre.
          </p>
          <p>
            Dine venner ser optagede tidsrum som tidsintervaller og om et tidsrum kom fra en
            kalender, du har markeret som arbejde eller skole, eller som en, du kan springe over
            eller aldrig springer over. Det er det, der lader os skelne mellem "kunne tage fri" og
            "ikke muligt". Er vi i tvivl om en heldagsaftale, kan de se, at du måske kan, aldrig
            hvad aftalen er. Aftaler, I er blevet enige om i appen, tæller også som optaget for dem,
            der skal med, også i dine andre grupper, men kun som tidsrum, aldrig hvad aftalen er. Er
            din kalender ikke blevet opdateret i to dage eller mere, kan dine venner også se,
            hvornår den sidst blev det, så de ved, at noget kan have ændret sig.
          </p>
          <p>
            I en gruppe kan alle se dit navn og dit billede, og alles kalendere tæller med, når en
            af jer finder en dag, også deres, der ikke er venner. Ellers kan vi ikke finde et
            tidspunkt, der passer alle. De medlemmer, der ikke er dine venner, viser vi ikke,
            hvornår du er optaget. De ser kun de dage, vi finder, og hvor mange der kan eller ikke
            kan, uden dit navn.
          </p>
          <p>
            For at finde dagene sender vi de tidsrum, dine venner ville se, til telefonen eller
            browseren hos den, der planlægger, uden navn og uden noget, der siger, hvis de er. Er
            der flere i gruppen, som den, der planlægger, ikke er venner med, kan man ikke se, hvem
            af dem et tidsrum hører til. Er du den eneste, kan det kun være dit. Appen viser det
            ikke, men den, der planlægger, kan regne ud, at det var dig, der ikke kunne en dag, og
            med teknisk viden læse dine optagede tidsrum, som deres telefon får dem. Vil du ikke
            have det, så forlad gruppen, eller lad være med at forbinde en kalender.
          </p>
          <p>
            Vi bruger også alles tidsrum i en gruppe til at finde dage til en blind date. En aftale,
            der kom af en blind date, viser vi ikke for resten af gruppen, heller ikke som optaget
            tid. Du kan slå Blind date fra for hver gruppe på gruppens side; det valg gemmes på dit
            medlemskab og slettes med det.
          </p>
          <p>
            Hverken venner eller medlemmer kan se din e-mailadresse, navnene på dine kalendere
            (heller ikke dem, du selv har givet dem), hvilke konti du har forbundet eller hvad dine
            aftaler hedder. Vi gemmer slet ikke titler på aftaler i dine kalendere, så der er intet
            at afsløre. Én undtagelse: har du logget ind med din e-mail og ikke valgt et navn på din
            profil, er det navn, medlemmer ser, delen af din e-mailadresse før @ (for eksempel
            "anna.jensen" for anna.jensen@example.com). Resten af adressen vises aldrig.
          </p>

          <p>
            Har du sagt ja til AI'en, tæller dine vigtige aftaler med, når datoerne i en afstemning
            får en score. De andre i gruppen ser kun scoren for hver dato, aldrig dine aftaler eller
            hvem der påvirkede den. I en lille gruppe kan en lav score alligevel pege på en af
            medlemmerne.
          </p>
          <p>
            Alle, der har en gruppes invitationslink, kan se gruppens navn, beskrivelse og billede
            (eller, uden et, billedet af den, der lavede linket), og hvor mange medlemmer den har,
            og kan blive medlem, i de syv dage linket virker. Behandl et invitationslink som en
            adresse, du kun sender til dem, du vil have med i gruppen. Når du forlader en gruppe,
            holder de andre medlemmer op med at se noget om dig i den fra da af, og din kalender
            tæller ikke længere med. Dine venner kan stadig se, hvornår du er optaget, til du
            fjerner dem. Den, der lavede en gruppe, kan slette den, hvilket fjerner den for alle
            medlemmer på én gang.
          </p>
          <p>
            En ven kan føje dig til en gruppe uden at spørge først. Slår du notifikationer til, får
            du besked, vi skriver i gruppen i en uge, hvem der gjorde det, og du kan forlade den når
            som helst. Har du forladt gruppen før eller sagt nej til den inden for de sidste seks
            måneder, bliver du spurgt i stedet, og det samme gælder, til vi har fortalt dig, at
            venner kan det. De andre i gruppen kan se dit navn og billede, så snart du er med.
          </p>
          <p>
            Den, der ikke er din ven, kan kun spørge. Du får en venneanmodning, der viser, hvilken
            gruppe den gælder, og først når du siger ja, bliver I venner, og du kommer med i
            gruppen. Alle, der kender den e-mailadresse, du bruger hos os, kan også invitere dig til
            en gruppe med den, og også her kommer du kun med, hvis du siger ja. Den, der inviterer
            dig med e-mail, får ikke at vide, om adressen har en konto hos os, og ser ikke dit navn,
            før du har sagt ja. Medlemmer af gruppen, der kender dig fra en anden gruppe eller er
            dine venner, kan se, at du er inviteret. Siger du nej tak til en invitation, får ingen
            besked, og du kan ikke få en ny til den gruppe de næste seks måneder, men du kan stadig
            blive medlem med et link.
          </p>
          <p>
            Når nogen foreslår en aftale, kan alle i gruppen se den, de datoer, der er tilbudt, dens
            sted og note, og hvad hver enkelt har svaret på hver dato. Siger du nej til en dato, kan
            de andre se, at du ikke kunne den. Kan du ifølge din kalender ikke en uge af en aftale,
            der gentages, ser dine venner dit navn, og de andre kun, at nogen ikke kan. Siger du
            hvorfor, ser kun den, der foreslog aftalen, det. Mens du svarer, viser vi din egen
            kalender omkring hver dato, men kun for dig, og kun hvornår du er optaget og i hvilken
            af dine kalendere.
          </p>
        </>
      ),
    },
    {
      title: "Det kan den, der driver tjenesten, se",
      body: (
        <>
          <p>
            Tjenesten drives af én person, som har en admin-visning for at holde tjenesten kørende
            og hjælpe folk, der tager kontakt. Den viser alles navne, hvornår de oprettede sig og
            sidst loggede ind, hvor mange grupper og kalendere de har, alle grupper med deres
            medlemmer, og hvilke kalendertjenester hver person har forbundet, og om de
            synkroniserer. Den viser ikke e-mailadresser, optagede tidsrum eller noget om dine
            aftaler. Dertil kommer de rapporter, folk har sendt: hvad der blev rapporteret, hvorfor
            og teksten, som den stod. Vedkommende ser dem, men aldrig, hvem der sendte dem.
          </p>
          <p>
            Derfra kan vedkommende slette en gruppe, fjerne nogen fra en gruppe, slette en konto
            eller opdatere en kalender, der er holdt op med at synkronisere. Som den, der driver
            tjenesten, kan vedkommende også tilgå databasen direkte, når det er nødvendigt for at
            drive eller reparere tjenesten. Vedkommende kigger ikke på dine data af andre grunde.
          </p>
        </>
      ),
    },
    {
      title: "Hvor det opbevares",
      body: (
        <p>
          Data gemmes hos vores databaseudbyder, Supabase, og hjemmesiden leveres af Vercel.
          Login-e-mails sendes af Resend, som får din e-mailadresse for at kunne sende dem. Alle tre
          fører almindelige tekniske logfiler for at drive deres tjenester. For at ingen kan få os
          til at sende mængder af login-e-mails, gemmer vi i et døgn, hvornår en sådan e-mail blev
          sendt, og en kode lavet ud fra modtagerens adresse, som ikke kan regnes tilbage til
          adressen. AI i appen går gennem Anthropic, som beskrevet ovenfor. Notifikationer i
          iPhone-appen sendes gennem Apples notifikationstjeneste, som får beskeden for at kunne
          levere den. Steder i planer slås op på Apples kort, når en regel spørger til, hvor lang
          tid der er derhen. Vi bruger ingen analyse- eller reklamesporing. Din browser gemmer din
          login-session, så du forbliver logget ind, det sprog, du har valgt, og en kopi af din egen
          gruppeliste, dine kalenderforbindelser og om du har admin-adgang, så siderne åbner med det
          samme. Kopien slettes, når du logger ud, og gemmes aldrig i mere end en uge. Intet om
          andres kalendere gemmes i din browser. I iPhone-appen ligger dit login i telefonens
          nøglering og slettes, når du logger ud. Appen gemmer også det sprog og udseende, du har
          valgt, telefonens kalenderforbindelse, og hvad AI&apos;en fandt ud af om aftalerne i din
          egen kalender og dine svar om rejser, så den ikke spørger igen. Til widgetten gemmer den
          dine næste aftaler, hvem der er med, hvad der venter på dit svar, og hvad der står i din
          egen kalender de næste otte uger; det slettes, når du logger ud. Intet om andres kalendere
          gemmes på telefonen.
        </p>
      ),
    },
    {
      title: "Hvor længe vi gemmer det",
      body: (
        <>
          <p>Vi gemmer kun dine oplysninger, så længe der er brug for dem. Hver nat sletter vi:</p>
          <ul className="list-disc space-y-2 pl-5">
            <li>
              foreslåede aftaler 12 måneder efter, at deres sidste dato var slut, sammen med
              datoerne, svarene, hvem der var inviteret, og hvorfor nogen ikke kunne. En aftale, der
              gentages, gemmes, til den bliver aflyst;
            </li>
            <li>
              aflyste aftaler og aftaler, der ikke fandt en dato, 30 dage efter de blev lukket. Er
              en slettet aftale endnu ikke ude af din kalender, husker vi kun, at den skal fjernes,
              i højst 30 dage;
            </li>
            <li>invitations- og venskabslinks 30 dage efter, at de er holdt op med at virke;</li>
            <li>
              venneanmodninger, der ikke blev sagt ja til, 30 dage efter, at de blev sendt, også
              dem, der blev afvist eller trukket tilbage;
            </li>
            <li>hvor mange gange du har søgt efter nogen, natten efter;</li>
            <li>notatet om, at du har slået en e-mailadresse op, efter et døgn;</li>
            <li>koden for en adresse, vi har sendt en login-e-mail til, efter et døgn;</li>
            <li>notatet om dine AI-svar efter 30 dage;</li>
            <li>AI&apos;ens svar om planer, som regler spurgte til, efter 30 dage;</li>
            <li>
              hvor lang tid der er til stederne i planer, som regler spurgte til, efter 7 dage;
            </li>
            <li>dine svar på spørgsmål i dine egne regler 30 dage efter datoen;</li>
            <li>hvornår en regel sidst fandt en dag med en gruppe, efter et år;</li>
            <li>blind dates dagen efter datoen. Svarene er slettet, så snart det blev afgjort;</li>
            <li>hvornår du var optaget under en aftale, så snart aftalen er slut;</li>
            <li>tider, du selv har tilføjet, 30 dage efter, at de er slut;</li>
            <li>
              rapporter 180 dage efter, de blev sendt, eller før, når den, der driver tjenesten, har
              behandlet dem;
            </li>
            <li>oplysningerne om dine vigtige aftaler 30 dage efter, at de sidst blev sendt;</li>
            <li>forsøg på at forbinde en kalender, der aldrig blev færdige, efter 7 dage;</li>
            <li>
              afslåede invitationer til en gruppe 6 måneder efter, at de blev sendt. Derefter kan du
              blive inviteret igen.
            </li>
          </ul>
          <p>
            Optagede tidsrum bliver erstattet, hver gang vi opdaterer dine kalendere, og dækker kun
            fra en uge tilbage til tolv måneder frem. Alt andet, altså din konto, dine
            kalenderforbindelser, dine grupper, dine venner, hvem du har været i en gruppe med, og
            de personer, du har blokeret, gemmes, indtil du selv sletter det eller sletter din
            konto. At du har forladt en gruppe, gemmes, til gruppen slettes, du kommer med i den
            igen, eller du sletter din konto.
          </p>
          <p>
            Telefonens nøgle til notifikationer gemmes, til du logger ud, Apple melder, at appen er
            fjernet fra telefonen, eller du sletter kontoen. Nøglen, vi vækker appen med, gemmes,
            til du fjerner telefonens kalendere, Apple melder, at appen er fjernet, eller du sletter
            kontoen. En besked, der ikke kunne sendes, slettes efter højst et døgn.
          </p>
          <p>
            Dit ja til AI'en gemmes, så længe du har kontoen, eller til du trækker det tilbage.
            Mærkater og rettelser gemmes kun på din telefon, til du trækker dit ja tilbage, logger
            ud eller sletter appen. Det, du har bedt os huske i Tilføj til kalender, gemmes kun på
            din telefon, til du sletter det, logger ud eller sletter appen.
          </p>
        </>
      ),
    },
    {
      title: "Sletning af dine data",
      body: (
        <>
          <p>
            Fjerner du en kalenderkonto under Forbundne kalendere, slettes dens optagede tidsrum og
            adgangsoplysninger fra os med det samme. For også at stoppe det hos udbyderen skal du
            fjerne vores adgang i indstillingerne for din Google- eller Microsoft-konto eller slette
            den app-specifikke adgangskode på account.apple.com/account/manage. Telefonens kalendere
            holder appen op med at læse, når du fjerner telefonen, eller når du slår adgang til
            Kalendere fra under {APP_LABEL} i telefonens Indstillinger.
          </p>
          <p>
            Forlader du en gruppe, bliver du fjernet med det samme, og de andre medlemmer holder op
            med at se noget om dig i den. Det gælder også dine venner, men de er stadig dine venner,
            til du fjerner dem under Venner. Var du det sidste medlem, bliver gruppen slettet sammen
            med dig.
          </p>
          <p>
            Vil du slette din konto helt, så gør det under Slet konto på din profil, eller skriv til{" "}
            {mail}. Alt, der hører til den, bliver slettet med det samme: dine kalendere, optagede
            tidsrum, adgangsoplysninger, venner, venneanmodninger og gruppemedlemskaber. Grupper,
            hvor du var det eneste medlem, bliver også slettet. Grupper med andre medlemmer
            fortsætter uden dig. Loggede du ind med Apple, afbryder vi først dit Apple-login hos
            Apple, så vi ikke længere står under Log ind med Apple i din Apple-konto.
          </p>
        </>
      ),
    },
    {
      title: "Kontakt",
      body: (
        <p>
          {APP_NAME} drives af Asbjørn Morris Bay, en privatperson i Danmark, som er dataansvarlig
          for dine oplysninger. Spørgsmål om denne politik eller dine data: {mail}.
        </p>
      ),
    },
  ],
};

const en: LegalCopy = {
  title: "Privacy policy",
  updated: "Last updated 1 January 2027",
  sections: [
    {
      title: "In short",
      body: (
        <p>
          {APP_NAME} helps a group find a time that works for everyone. To do that we store only
          when you are busy: never the titles, places, notes or guests of your events. In the iPhone
          app you can see them yourself in your calendar, but they stay on the phone. We only write
          to your calendar when you ask us to: we then add events your group has agreed on to the
          calendar you chose as your primary calendar. Anyone with an account can search for your
          name and see your name and picture, unless you turn it off, but only your friends can see
          when you are busy. In a group your calendar counts for everyone, also those who
          aren&apos;t your friends, but without your name (see What your groups and friends can
          see). Your data is not sold, not used for advertising, and not shared with anyone outside
          the service. With your yes, the AI can read the names of your calendars and, in the iPhone
          app, the titles of your events: they are sent to Anthropic, but not stored by us (see AI).
          We store only when your important events start and how important they are, so dates can be
          ranked for your group, and our guess at how much of the day your all-day events take, both
          without titles.
        </p>
      ),
    },
    {
      title: "What we store",
      body: (
        <>
          <ul className="list-disc space-y-2 pl-5">
            <li>
              <Term>Your account:</Term> your email address, and your name if you sign in with
              Google or Apple, or a name you choose when you sign up or on your profile. If you hide
              your email when signing in with Apple, we only get the address Apple forwards from. If
              you sign in with your email and have not chosen a name, we use the part of your email
              address before the @. And the language you use the app in, so emails from us come in
              that language. We also keep when we told you that others can find you by your name:
              only from then on can people you don&apos;t know do so. And whether you turned it off.
            </li>
            <li>
              <Term>Your profile picture:</Term> if you choose one. It is made into a small square
              on your phone before it is sent, and what a camera stores in a photo, such as where it
              was taken, is left out. Your groups, your friends and anyone who searches for your
              name can see it. It is kept until you change or remove it, and deleted with your
              account.
            </li>
            <li>
              <Term>Group pictures:</Term> a picture a member chose for a group, made the same way,
              and who chose it. Everyone in the group can see it and change or remove it. It is
              deleted with the group.
            </li>
            <li>
              <Term>Connected calendars:</Term> which accounts you connected (for example the email
              address of a Google account), the names of their calendars and any name you give one
              yourself, the category and priority you give each one (work, school, personal, other,
              or a name of your own that only you see; free, can skip, normal, never skip), whether
              it counts, which one is your primary calendar, and whether we may add events
              automatically. If you change the priority of a time slot, we keep the calendar, start,
              end and priority until you reset it or remove the calendar.
            </li>
            <li>
              <Term>Busy times:</Term> the start and end of each busy period, for roughly the next
              twelve months. Overlapping events are merged into one period. Event titles,
              descriptions, locations and attendees are never stored. Google and Microsoft are never
              asked for them. Apple and calendar links always send whole events, so those details
              are removed before anything is saved. In the iPhone app, we show your own events&apos;
              titles, places and notes in your calendar, read straight from the phone. Only the
              times leave the phone.
            </li>
            <li>
              <Term>Groups:</Term> the name of each group you are in, the short description of what
              the group is for if anyone wrote one, who else is in it, who made it, and the invite
              links made for it. If a friend added you to the group, we keep who. If you leave a
              group, we remember it, so your friends can&apos;t add you to it again without asking.
              Invite links are stored as a fingerprint that cannot be turned back into a working
              link. Invitations to groups: who invited whom, and whether the invitation is still
              open or was declined. When you look up an email address to invite someone, we only
              note that you did, so we can limit how many you can look up in a day. The address is
              not stored. Anyone holding an invite link can see, without signing in, the group's
              name and description, how many are in it, the name of whoever made the link, and the
              group's picture or, without one, the picture of whoever made the link.
            </li>
            <li>
              <Term>Friends:</Term> who your friends are, and since when. Friend requests: who asked
              whom, when, whether it was answered, whether it was taken back, and the group it is
              about, if there is one. Who you have shared a group with or become friends with
              through a link, so you can find each other again, even once the group is gone, until
              one of you removes the other. For a friend link, whether a yes to it makes you friends
              at once, and whether anyone has used it for that. Anyone holding a friend link can
              see, without signing in, the name and picture of whoever made it. When you search for
              someone, we only keep how many times you searched that day, so there can be a limit.
              What you searched for is not kept.
            </li>
            <li>
              <Term>Suggested events:</Term> events suggested in your groups: what kind of event it
              is, the dates offered, who suggested it, a place and a note if whoever suggested it
              wrote them, and how each person answered each date: can, can but would rather not, or
              can't. If whoever suggested it said yes to the AI, also what the AI expects the event
              to involve (see AI). For an event that repeats every week, for each of the coming
              weeks we keep who can't make it and whether it is off, from your calendars; it is
              deleted once the week has passed.
            </li>
            <li>
              <Term>Why you can&apos;t make it:</Term> if you say in the app why you can&apos;t make
              an event, we keep the reason (for example work or school) and, if you wrote or said it
              yourself, a short line that you have seen and sent. Only whoever suggested the event
              can see it. You can remove it again on the event or under Your data, and it is deleted
              with the event.
            </li>
            <li>
              <Term>Events in your calendar:</Term> which events we added to your primary calendar,
              so it can take them out again if an event is cancelled.
            </li>
            <li>
              <Term>What you have added yourself:</Term> times when you are away or busy that are
              not in a calendar, which you wrote or said to us: a short heading, when it starts and
              ends, whether you are away or busy, and the category and priority you gave it. The
              sentence you wrote or said is not kept (see AI). If you put it in a calendar on your
              phone instead, we keep nothing: it is only there. Your friends can see that you
              can&apos;t make those times, but never the heading.
            </li>
            <li>
              <Term>Shortcuts:</Term> plans you saved to plan again with one tap: the name, the
              times, the days, the length, the place, the note and the deadline, and a picture if
              you choose one, made like your profile picture. Only you can see them, and they are
              kept until you delete them.
            </li>
            <li>
              <Term>Your rules:</Term> the rules you set for your time in the app, like &quot;not
              before 10:00 at weekends&quot; or &quot;at most two plans a week&quot;, and whether
              each is &quot;never&quot;, &quot;rather not&quot; or &quot;prefer&quot;. A rule can be
              about one of your groups or a person in them; only you see that. Your friends can see
              that you can&apos;t make the times the rules give, but never the rules themselves, and
              a &quot;prefer&quot; counts in the order of the dates without anyone seeing whose wish
              it is. The same goes for the times you said you can do despite your calendar, like
              &quot;Fridays in November from 17:00&quot;: in them, your calendar doesn&apos;t count
              in your groups&apos; searches. A rule can also fill in a plan for you as you make it,
              like &quot;football is always two hours at the pitch&quot;: that happens on your
              phone, and nobody can see that it was a rule. They are kept until you change or delete
              them. If a rule asks who is coming, we check it against the answers to the events you
              are invited to, and tell only you if it no longer fits.
            </li>
            <li>
              <Term>Periods in your rules:</Term> things no calendar holds that your rules can ask
              about, like &quot;I have the children&quot; in even weeks or &quot;exams&quot; from 10
              to 20 January: the name you give it, and the days. It can be about your family or your
              health if you write that. That is up to you, and saving it is your yes to us having
              it. Only you can see it; your friends see at most that you can&apos;t make it. We
              delete days that have passed, and the whole period once its days have passed and none
              of your rules use it. You can delete it at any time in Your rules.
            </li>
            <li>
              <Term>Times for your rules:</Term> if a rule asks about something particular in your
              calendar, like &quot;the day after a night shift&quot;, your phone finds it among your
              own events and only sends us when it is, never the title. The rule itself says what to
              look for, so together they can show when you have a night shift, for example, or see a
              doctor. Only you can see them; others see at most that you can&apos;t make it. They
              are replaced each time your phone sends them, and deleted when you delete the rule,
              when you withdraw your yes to AI, when you delete your account, and 30 days after they
              were last sent.
            </li>
            <li>
              <Term>Answers to your rules:</Term> if a rule asks something only you know, like
              &quot;have you been paid?&quot;, we keep your yes or no for the date you answer about.
              Only you can see it. We delete it 30 days after the date, when the event is deleted,
              and when you delete your account. If you have a rule that asks, or that you want to be
              told by, we check it once a day against the events you are going to, and tell only
              you.
            </li>
            <li>
              <Term>Rules that find a day:</Term> if you ask us to find a day when you haven&apos;t
              had plans with a group for a long time, we look once a day at when you last had an
              event in the app. If it has been too long, we find a day when everyone in the group
              looks free, and send a notification to you alone. The others are told nothing, and
              nothing is sent to them until you do it yourself. We keep when you were last told
              about the group, so you don&apos;t hear it too often. It is deleted after a year, when
              you leave the group, and when you delete your account.
            </li>
            <li>
              <Term>Blind date:</Term> on Sundays we look for a day in the next two weeks when most
              of a group is free, and ask those who can if they are up for it. We keep who was
              asked, and your answer. The answer is encrypted, has no time beside it, and is read
              only by our server when it counts. Nobody in the group is told what you said, and they
              can&apos;t see whether you answered either. If at least two of you are up for it, it
              becomes an event between you, and the others who were asked are told how many are
              going, but not who. Otherwise nobody hears any more about it. All answers are deleted
              as soon as it is settled, and the question by the day after the date. We also remember
              how many times in a row you left it unanswered, so we can stop sending notifications
              about it. That is deleted when you leave the group or delete your account. You can
              turn Blind date off for each group.
            </li>
            <li>
              <Term>More people on an event:</Term> once the date is set, those going can ask others
              in the group if they are in too. We keep who was asked, by whom and when, and whether
              they said no. Whoever is asked sees the event and who is going. Those going see who
              was asked and who said no. It is deleted together with the event, and when the person
              who was asked leaves the group or deletes their account.
            </li>
            <li>
              <Term>Something else at the same time:</Term> once an hour we look at whether
              something new has come into your calendar at the same time as an event you are going
              to. For that we keep when during the event you were busy when the date was set. Only
              the times, never what it is. If something new has come up, only you get a
              notification, and only once for each event. It is deleted when the event is over, and
              when you delete your account.
            </li>
            <li>
              <Term>Rules that have your yes ready:</Term> if you ask us to say yes for you when a
              group or a certain person suggests dates, we make your yes ready for the dates your
              calendar is free on. It is only sent when you press Send, and the others can&apos;t
              see that you have the rule.
            </li>
            <li>
              <Term>Your town for the weather:</Term> if one of your rules asks about the weather,
              like &quot;not in the rain&quot;, you pick a town from a list. We keep only the town,
              never an address, and only you can see it. We get the town&apos;s forecast from MET
              Norway, the Norwegian Meteorological Institute, and say neither who is asking nor why.
              We check your rules against the forecast when somebody looks for a date, and once a
              day against the events you are going to, and tell only you. You can always pick
              another town, and it is deleted with your account.
            </li>
            <li>
              <Term>Your town and how you get around:</Term> if one of your rules asks how long it
              takes to get there, like &quot;over 40 minutes away only at weekends&quot;, you pick
              your town, and car, bus and train, or bike. We keep only the two choices, and only you
              can see them. When someone plans something with you, we ask Apple&apos;s map how long
              it takes from the middle of your town to the place. Apple gets only the place, the
              middle of the town and the way to get there, never who is planning, who it is with or
              whose rule it is. The answer is kept for 7 days under a code that neither the place
              nor the town can be read from, and nobody is shown it. You can always pick again, and
              the choices are deleted with your account.
            </li>
            <li>
              <Term>The week of your winter holiday:</Term> if one of your rules asks about the
              winter holiday or all school holidays, you pick the week, usually week 7 or 8. We keep
              only the week, and only you can see it. We work the school holidays out ourselves and
              ask nobody. You can always pick the other week, and it is deleted with your account.
            </li>
            <li>
              <Term>Your yes to AI:</Term> whether you said yes to the AI, when, and which version
              of the text (see AI). Labels the AI makes of your events are kept only on your phone.
              When your important events start and how important they are, without titles, is stored
              by us, so dates can be ranked for your group. So is our guess at how much of the day
              an all-day event takes (see AI).
            </li>
            <li>
              <Term>Reports and blocks:</Term> if you report something, we keep what it is about (a
              group, an event or a member), the reason, your note and a copy of the text you
              reported, as it stood in the app. Whoever you report is not told it was you. If you
              block someone, we keep who and when, so their invitations and friend requests
              don&apos;t reach you, and neither of you finds the other when searching.
            </li>
            <li>
              <Term>Access credentials:</Term> what is needed to keep your calendars up to date:
              access tokens from Google or Microsoft, an app-specific password for your Apple
              account, or a calendar link, and if you sign in with Apple, a key from Apple used only
              to end your Apple sign-in when you delete your account. These are encrypted before
              they are stored, and the key is kept separately from the database.
            </li>
            <li>
              <Term>Notifications:</Term> if you turn on notifications in the iPhone app, we keep
              the phone&apos;s key from Apple that the messages are sent to, the language they are
              written in, and the kinds you switched off. The message itself is not kept once it is
              sent. It can name an event, a group and whoever suggested something, wants to be
              friends or added you to a group, and it is sent through Apple&apos;s notification
              service. If you connected the phone&apos;s calendars, we also keep the phone&apos;s
              key with them, even with notifications off. With it we can only wake the app so it
              sends your busy times: nothing shows on the phone.
            </li>
          </ul>
          <p className="mt-3">
            If you invite friends from your contacts in the iPhone app, we only see the people you
            pick, and only on the phone: the message with the invitation is sent from your own
            phone, and we keep no names, numbers or emails from your contacts.
          </p>
          <p className="mt-3">
            Signed in, you can see all of this about yourself, and download a copy, under{" "}
            <Link to="/profile/data" className="underline underline-offset-2">
              Profile, Your data
            </Link>
            .
          </p>
        </>
      ),
    },
    {
      title: "How it is used",
      body: (
        <>
          <p>
            Busy times are used only to show you and your friends when you are free, and to find
            times that suit you and the people you share a group with. We refresh them about once an
            hour, and again when someone in one of your groups or a friend plans with you or looks
            at your calendars together, so they stay current. The iPhone app sends the phone&apos;s
            calendars itself, when you open it, when they change while it is open, and now and then
            in the background, when the iPhone allows it. If they aren&apos;t fresh when someone
            plans with you, we wake the app so it sends them again, and if they are more than two
            days old, we ask you to open it, if you turned on notifications. For that the phone gets
            a key of its own, which can only update the phone&apos;s busy times.
          </p>
          <p>
            If you chose a primary calendar, we use your access to it to add the events you agree
            on: when you press Add to my calendar, or on our own if you switched on Add
            automatically. The entry holds the event&apos;s name, the group&apos;s name and the
            names of the others taking part. If the event is cancelled, we take it out again. We
            never change or delete any other event in your calendar. For now this works with Apple
            calendars, and with the calendars on your phone in the iPhone app. The app adds those
            entries itself, while it is open or working in the background, and each entry carries a
            link back to the event in the app.
          </p>
          <p>
            When you choose a password, or sign in with one, your browser or the app checks it
            against Have I Been Pwned, a public list of passwords from known data leaks, so a
            password that is easy to guess gets caught. Only the first 5 characters of a hash of the
            password are sent, and the password itself never leaves your device.
          </p>
          <p>
            Our use and transfer of information received from Google APIs adheres to the{" "}
            {googlePolicyLink("Google API Services User Data Policy")}, including the Limited Use
            requirements.
          </p>
        </>
      ),
    },
    {
      id: "ai",
      title: "AI",
      body: (
        <>
          <p>
            Our AI is Claude, an AI model from Anthropic. Nothing is sent to Anthropic until you
            have said yes to the AI. We ask on My calendar and the first time you use one of the AI
            buttons. You can use the app without it, and you can always change your answer under
            Profile, Your data.
          </p>

          <p>
            <Term>What you write or say yourself.</Term> If you choose Plan with AI, what you write
            or say about the event is sent to Anthropic. With it go today&apos;s date, the months
            that can be planned in, and the language you use the app in. When you add details, what
            you wrote before and the event&apos;s settings so far go too. Nothing else: not your
            calendars, not when anyone is busy, and not the names of your group or its members. If
            you name someone yourself, the name is sent as you wrote it, and we find the person in
            the group on your device. Anthropic answers with settings for the event, which you see
            and can change before anything is sent to the group.
          </p>
          <p>
            <Term>Add to calendar.</Term> If you use Add to calendar, what you write or say about
            when you are away or busy is sent to Anthropic. With it go today&apos;s date and the
            language you use the app in, and when you add details, what you wrote before and what
            you see on screen. If you have asked us to remember what to call something, those names
            go with it too. Nothing else: not the names of your calendars and not what is in them.
            If you mention a calendar, a place or a person yourself, it is sent as you wrote it, and
            the app finds the calendar on your phone. Anthropic answers with times and a guess at
            their category and priority, which you see and can change before anything is kept. What
            you ask us to remember is kept only on your phone, and you can delete it in the same
            place. Only when you press Save do we keep the times (see What we store), and never the
            sentence you wrote or said. The AI reads nothing from your calendar to do this.
          </p>
          <p>
            <Term>Your rules in your own words.</Term> If you write or say your rules in the app, it
            is sent to Anthropic with today&apos;s date and the language you use the app in, and
            when you add details, what you wrote before and the suggestions you see on screen,
            periods like &quot;I have the children&quot; included. So if you mention health
            yourself, that is sent too. Nothing else: not the rules and periods you already have,
            not your calendars and not the names of your groups or the people in them: if you
            mention a name yourself, we find the group or person afterwards, on our side. Anthropic
            answers with suggested rules, which you see and can change. Only when you press Save do
            we keep the rules and periods (see What we store), and never what you wrote or said.
          </p>
          <p>
            <Term>Why you can&apos;t make it.</Term> If you write or say in the app why you
            can&apos;t make an event, it is sent to Anthropic with today&apos;s date and the
            language you use the app in. Nothing else: not the event, not the dates and not names.
            Anthropic answers with a short line and sometimes a suggested rule for your time. You
            see both first: the line is sent only when you press Send, and the rule is kept only if
            you switch it on. Whoever suggested the event sees only the line, never what you wrote
            or said, and never the rule. If you pick one of the ready-made reasons instead, the AI
            is not used.
          </p>
          <p>
            When you suggest an event, we also ask Anthropic what it usually involves for the people
            going: a late night, alcohol, a long journey or hard exercise, how tiring it is, and
            whether it is outdoors. Only the event&apos;s name, place and note as you wrote them go
            with it, and the time of day and how long it lasts: not the dates, not your calendars
            and not the group. The answer is kept with the event, so we can warn the people invited
            when a date would get in the way of something important to them, and it is deleted with
            the event.
          </p>
          <p>
            <Term>Rules about what the plan is.</Term> If a rule asks about the plan itself, like
            &quot;dinner only at weekends&quot; or &quot;only if it&apos;s free&quot;, we ask
            Anthropic to read the plan when someone in one of the rule&apos;s groups is planning,
            also while the plan is being made, and when the date is near. We send the plan&apos;s
            name, place and note, whether it is a meeting or a trip, and what the rule asks: a kind
            from a fixed list, or the words in the rule. Never whose rule it is, what it does, the
            dates or anyone&apos;s calendar. Anthropic answers yes, no or can&apos;t tell. It takes
            a yes to AI from whoever is planning, and words from a rule are sent only with a yes
            from the person who wrote it. We keep the answer for 30 days under a code that neither
            the plan nor the rule can be read from. If a rule asks how long it takes to get there,
            we send only the plan&apos;s name and place, and Anthropic answers with the place&apos;s
            full name, which we look up on Apple&apos;s map.
          </p>

          <p>
            <Term>The AI reads your calendar.</Term> With your yes, this is sent too:
          </p>
          <ul className="list-disc space-y-2 pl-5">
            <li>
              the names of your calendars, without email addresses and links, and the kind of
              account they are in, when a calendar has no category, so we can guess it (work,
              school, personal or other). In the iPhone app a few of the calendar&apos;s event
              titles go along. We keep only the category, marked as guessed until you pick one
              yourself. A category you picked or removed yourself is never changed;
            </li>
            <li>
              in the iPhone app, the titles of your events, read on the phone, together with the
              calendar&apos;s name, whether the event lasts all day, the time of day it usually
              starts, how long it lasts and how often it repeats. The AI judges what the event is,
              how important it is, what should not come right before it, for example that an exam is
              important, and how much of the day an all-day event takes. If you write that a
              judgement is wrong, your explanation goes along, and your earlier corrections (the
              event&apos;s title, the calendar&apos;s name, your explanation and the new judgement)
              go along with later ones;
            </li>
            <li>
              in the iPhone app, for the events the AI judged a flight or a journey: the title, the
              place, the calendar&apos;s name and whether the event lasts all day. The AI answers
              whether it is a flight, a train or a bus, and between which cities. The phone pairs
              the way out with the way home and asks you about every trip it finds, and about what
              it can&apos;t pair, such as a flight out with no flight home. A trip only counts once
              you have said yes to it. The cities and trips are kept only on your phone;
            </li>
            <li>
              in the iPhone app, for each of your important events: when it starts, how important it
              is, what you should not do the evening before, and how many days it needs to prepare.
              Without title, kind or reason. It is stored by us, so a vote&apos;s dates can be
              ranked for your whole group;
            </li>
            <li>
              in the iPhone app, for each of your all-day events: our guess at how much of the day
              it takes (nothing, only the daytime, all of it, or that we can&apos;t tell). Without
              title, kind or reason. It is stored by us with the time slot, so times can be
              suggested when you are free after all. You can always correct the guess on the event,
              and then your own choice counts. If you say no to a date on an event we can&apos;t
              tell about, we store it as busy.
            </li>
          </ul>
          <p className="mt-3">
            Never notes, guests or dates, places only for flights, trains and buses, and nothing
            about the others in your groups. Event titles can reveal private things, for example
            about health. We tell the AI never to guess at health, but the title is sent as you
            wrote it. That is why yes is voluntary, and the app works without it. The basis is your
            consent, and you can withdraw it at any time; that does not change what has already
            happened.
          </p>
          <p>
            The judgements (labels) are kept only on your phone, never by us. We use them to warn
            you when a date falls right before something important, such as an exam. The same goes
            for the trips and what you answered about them. If you withdraw your yes, the labels,
            the trips and your corrections on the phone are deleted at once. They are also deleted
            when you sign out or delete the app, and they are not part of the copy you can download.
            Under Your data you can see how many labels the phone holds. We store that you said yes,
            when, and which version of this text you said yes to. If the AI is allowed to do more
            with your calendar, we ask you again.
          </p>
          <p>
            What is shared about your important events is replaced every time the app sends it, so
            what the phone no longer lists disappears at once. It is deleted when you withdraw your
            yes, when you delete your account, and 30 days after it was last sent. We use it only to
            give the dates of a vote a score from the group&apos;s important events. The others in
            the group see only the score for each date, never who or what affected it; in a small
            group, though, a low score can point at one of them.
          </p>
          <p>
            Our guess at an all-day event goes with the time slot and is replaced every time the
            phone sends your calendars. It is deleted when you withdraw your yes, and the all-day
            event then counts as busy again, unless you chose otherwise yourself.
          </p>
          <p>
            <Term>At Anthropic and with us.</Term> Anthropic does not use what we send to train its
            models, and normally deletes it within 30 days. Anthropic is in the United States, so it
            is processed outside the EU. We ourselves do not keep the text, the titles or the
            answers, apart from what you save or send yourself. We only note that an answer was
            fetched, for whom and for what (such as Plan with AI), and how large it was, so the
            number of answers each person fetches a day can be limited. The note is deleted after 30
            days, or when you delete your account, and you can see your count under Your data.
          </p>
          <p>
            If you press Speak, your browser turns your speech into text: Chrome sends the sound to
            Google, Edge to Microsoft, and Safari to Apple or does it on your device. In the app for
            iPhone it is Apple&apos;s speech recognition, which runs on your phone where it can, and
            otherwise at Apple. We only get the text. If you would rather not, you can type instead.
          </p>
        </>
      ),
    },
    {
      title: "What your groups and friends can see",
      body: (
        <>
          <p>
            Anyone with an account can search for your name and see your name, your picture and how
            many friends you have in common, so people who know each other can find each other. You
            can turn it off under Settings. Then only people you know can find you and ask to be
            friends: your friends, and those you share or have shared a group with. A search needs
            at least three letters, or a whole name of two, and shows at most ten people. It never
            shows who your friends are or when you are busy. If you haven&apos;t chosen a name, and
            none came with your sign-in, nobody can find you by searching. If one of you has blocked
            the other, you don&apos;t find each other. If you had an account before this was added,
            people you don&apos;t know can only find you once we have told you about it in the app
            or on the website.
          </p>
          <p>
            Only your friends can see when you are busy. You are friends when one of you has asked
            and the other has said yes, or when one of you has sent a friend link and the other has
            said yes on the link&apos;s page. Only the first to say yes that way becomes a friend at
            once. Anyone else who gets the link has to ask. It always goes both ways: you see the
            same about each other. If you say no, whoever asked is not told, but can ask again after
            30 days. You can take back a request you sent yourself until it gets a yes. Either of
            you can stop at any time under Friends, and from then on neither of you sees when the
            other is busy. The same happens when one of you blocks the other.
          </p>
          <p>
            Being in a group together doesn&apos;t make you friends. The one exception is people who
            were already in a group together when friends were added to the app: they could see when
            each other were busy before that, and became friends then. You can remove them under
            Friends like anyone else.
          </p>
          <p>
            Your friends see busy periods as time ranges, plus whether a range came from a calendar
            you marked as work or school, or as one you can skip or never skip, which is what lets
            us tell "could take time off" apart from "not possible". If we can't tell about an
            all-day event, they can see that you might make it, never what the event is. Plans
            agreed in the app also count as busy for those going, in your other groups too, but only
            as time ranges, never what the plan is. If your calendar hasn&apos;t been updated for
            two days or more, your friends also see when it last was, so they know something may
            have changed.
          </p>
          <p>
            In a group, everyone can see your name and your picture, and everyone&apos;s calendar
            counts when one of you looks for a day, also those of members who aren&apos;t friends.
            Otherwise we can&apos;t find a time that works for everyone. We don&apos;t show the
            members who aren&apos;t your friends when you are busy. They only see the days we find,
            and how many can or can&apos;t make them, without your name.
          </p>
          <p>
            To find the days, we send the times your friends would see to the phone or browser of
            whoever is planning, without a name and without anything that says whose they are. If
            there are several people in the group that the person planning isn&apos;t friends with,
            nobody can tell which of them a time belongs to. If you are the only one, it can only be
            yours. The app doesn&apos;t show it, but the person planning can work out that it was
            you who couldn&apos;t make a day, and with technical knowledge read your busy times as
            their phone receives them. If you don&apos;t want that, leave the group, or don&apos;t
            connect a calendar.
          </p>
          <p>
            We also use everyone&apos;s times in a group to find days for a blind date. An event
            that came from a blind date isn&apos;t shown to the rest of the group, not even as busy
            time. You can turn Blind date off for each group on the group&apos;s page; that choice
            is kept on your membership and deleted with it.
          </p>
          <p>
            Neither friends nor members see your email address, the names of your calendars
            (including names you gave them), which accounts you connected, or what any of your
            events are called. We never store the titles of events in your calendars at all, so
            there is nothing there to reveal. One exception to keep in mind: if you signed in with
            your email and have not chosen a name on your profile, the name members see is the part
            of your email address before the @ (for example "anna.jensen" for
            anna.jensen@example.com). The rest of the address is never shown.
          </p>

          <p>
            If you said yes to the AI, your important events count when the dates of a vote get a
            score. The others in the group see only the score for each date, never your events or
            who affected it. In a small group a low score can still point at one of the members.
          </p>
          <p>
            Anyone holding a group&apos;s invite link can see the group&apos;s name, description and
            picture (or, without one, the picture of whoever made the link) and how many members it
            has, and can join it, for the seven days the link works. Treat an invite link like an
            address you would only send to people you want in the group. Leaving a group stops the
            other members seeing anything about you in it from then on, and your calendar no longer
            counts there. Your friends can still see when you are busy, until you remove them. The
            person who made a group can delete it, which removes it for every member at once.
          </p>
          <p>
            A friend can add you to a group without asking first. If you turned on notifications,
            you are told, the group says for a week who did it, and you can leave at any time. If
            you left the group before, or said no to it within the last six months, you are asked
            instead, and the same goes until we have told you that friends can do this. The others
            in the group can see your name and picture as soon as you are in it.
          </p>
          <p>
            Anyone who isn&apos;t your friend can only ask. You get a friend request that shows
            which group it is about, and only when you say yes do you become friends and join the
            group. Anyone who knows the email address you use with us can also invite you to a group
            with it, and there too you only join if you say yes. Someone inviting you by email is
            not told whether the address has an account, and doesn&apos;t see your name until you
            say yes. Members of the group who know you from another group or are your friends can
            see that you were invited. If you say no thanks to an invitation, nobody is told, and
            you can&apos;t get a new one to that group for six months, though you can still join
            with a link.
          </p>
          <p>
            When someone suggests an event, everyone in the group sees it, the dates on offer, its
            place and note, and how each person answered each date. If you say you can't make a
            date, the others see that. If your calendar says you can&apos;t make a week of a
            repeating event, your friends see your name, and the others only that someone
            can&apos;t. If you say why, only whoever suggested the event sees it. While you answer,
            we show your own calendar around each date, to you only, and only when you are busy and
            in which of your calendars.
          </p>
        </>
      ),
    },
    {
      title: "What the person running the service can see",
      body: (
        <>
          <p>
            The service is run by one person, who has an admin view to keep the service working and
            to help people who get in touch. It shows everyone&apos;s name, when they signed up and
            last signed in, how many groups and calendars they have, every group with its members,
            and which calendar services each person connected and whether they are syncing. It does
            not show email addresses, busy times or anything about your events. In addition there
            are the reports people sent: what was reported, why, and the text as it stood. They see
            them, but never who sent them.
          </p>
          <p>
            From that view they can delete a group, remove someone from a group, delete an account,
            or refresh a calendar that has stopped syncing. As the operator they can also reach the
            database directly when that is needed to run or repair the service. They do not look at
            your data for any other reason.
          </p>
        </>
      ),
    },
    {
      title: "Where it is kept",
      body: (
        <p>
          Data is stored with our database provider, Supabase, and the website is served by Vercel.
          Sign-in emails are delivered by Resend, which receives your email address in order to send
          them. All three keep standard technical logs to run their services. So that nobody can
          make us send heaps of sign-in emails, we keep, for a day, when such an email was sent and
          a code made from the recipient&apos;s address, which can&apos;t be turned back into the
          address. AI in the app goes through Anthropic, as described above. Notifications in the
          iPhone app are sent through Apple&apos;s notification service, which receives the message
          in order to deliver it. Places in plans are looked up on Apple&apos;s map when a rule asks
          how long it takes to get there. We use no analytics or advertising trackers. Your browser
          keeps your login session so you stay signed in, the language you picked, and a copy of
          your own group list, your calendar connections and whether you have admin access, so pages
          open instantly. That copy is deleted when you sign out and is never kept for more than a
          week. Nothing about other people&apos;s calendars is stored in your browser. In the iPhone
          app, your login is kept in the phone&apos;s keychain and deleted when you sign out. The
          app also keeps the language and appearance you picked, the phone&apos;s calendar
          connection, and what the AI made of the events in your own calendar and your answers about
          trips, so it doesn&apos;t ask again. For the widget it keeps your next events, who is in
          them, what is waiting for your answer, and what is in your own calendar for the next eight
          weeks; that is deleted when you sign out. Nothing about other people&apos;s calendars is
          stored on the phone.
        </p>
      ),
    },
    {
      title: "How long we keep things",
      body: (
        <>
          <p>We keep your information only as long as it is needed. Every night, we delete:</p>
          <ul className="list-disc space-y-2 pl-5">
            <li>
              suggested events 12 months after their last date ended, along with their dates, the
              answers, who was invited and why anyone couldn&apos;t make it. A repeating event is
              kept until it is cancelled;
            </li>
            <li>
              cancelled events, and events that found no date, 30 days after they closed. If a
              deleted event is not out of your calendar yet, we only remember that it has to go, for
              at most 30 days;
            </li>
            <li>invite and friend links 30 days after they stopped working;</li>
            <li>
              friend requests that didn&apos;t get a yes, 30 days after they were sent, also those
              that were declined or taken back;
            </li>
            <li>how many times you searched for someone, the night after;</li>
            <li>the note that you looked up an email address, after a day;</li>
            <li>the code for an address we sent a sign-in email to, after a day;</li>
            <li>the note about your AI answers after 30 days;</li>
            <li>the AI&apos;s answers about plans that rules asked about, after 30 days;</li>
            <li>how long it takes to the places in plans that rules asked about, after 7 days;</li>
            <li>your answers to questions in your own rules 30 days after the date;</li>
            <li>when a rule last found a day with a group, after a year;</li>
            <li>
              blind dates the day after the date. The answers are deleted as soon as it is settled;
            </li>
            <li>when you were busy during an event, as soon as the event is over;</li>
            <li>times you added yourself, 30 days after they end;</li>
            <li>
              reports 180 days after they were sent, or sooner once the operator has dealt with
              them;
            </li>
            <li>the information about your important events 30 days after it was last sent;</li>
            <li>attempts to connect a calendar that never finished, after 7 days;</li>
            <li>
              declined group invitations 6 months after they were sent. You can then be invited
              again.
            </li>
          </ul>
          <p>
            Busy times are replaced every time we update your calendars, and only ever cover a week
            back to twelve months ahead. Everything else, meaning your account, your calendar
            connections, your groups, your friends, who you have shared a group with and the people
            you blocked, is kept until you remove it or delete your account. That you left a group
            is kept until the group is deleted, you join it again, or you delete your account.
          </p>
          <p>
            The phone&apos;s key for notifications is kept until you sign out, Apple reports that
            the app was removed from the phone, or you delete your account. The key we wake the app
            with is kept until you remove the phone&apos;s calendars, Apple reports that the app was
            removed, or you delete your account. A message that could not be sent is deleted after a
            day at most.
          </p>
          <p>
            Your yes to the AI is kept as long as you have the account, or until you withdraw it.
            Labels and corrections are kept only on your phone, until you withdraw your yes, sign
            out or delete the app. What you have asked us to remember in Add to calendar is kept
            only on your phone, until you delete it, sign out or delete the app.
          </p>
        </>
      ),
    },
    {
      title: "Removing your data",
      body: (
        <>
          <p>
            Removing a calendar account under Connected calendars deletes its busy times and
            credentials from our side immediately. To stop the provider&apos;s side as well, remove
            our access in your Google or Microsoft account settings, or delete the app-specific
            password at account.apple.com/account/manage. The app stops reading the phone&apos;s
            calendars when you remove the phone, or when you turn off Calendars under
            {APP_LABEL} in the phone&apos;s Settings.
          </p>
          <p>
            Leaving a group removes you from it straight away, and the other members stop seeing
            anything about you in it. That goes for your friends too, but they are still your
            friends until you remove them under Friends. If you were the last member, the group is
            deleted with you.
          </p>
          <p>
            To delete your account entirely, use Delete account on your profile, or email
            {mail}. Everything connected to it is deleted straight away: your calendars, busy times,
            credentials, friends, friend requests and group memberships. Groups where you were the
            only member are deleted too; groups with other members carry on without you. If you
            signed in with Apple, we first end your Apple sign-in at Apple, so {APP_NAME} no longer
            appears under Sign in with Apple in your Apple account.
          </p>
        </>
      ),
    },
    {
      title: "Contact",
      body: (
        <p>
          {APP_NAME} is run by Asbjørn Morris Bay, a private individual in Denmark, who is the data
          controller for your information. Questions about this policy or your data: {mail}.
        </p>
      ),
    },
  ],
};

/** Both languages, for the iPhone app's own copy of this page (e2e/helpPages.parity.ts). */
// The copy stays in the page file (CLAUDE.md, Languages); a change here reloads the page.
// eslint-disable-next-line react-refresh/only-export-components
export const COPY = { da, en };

export default function Privacy() {
  const { lang } = useLang();
  return <LegalPage copy={lang === "da" ? da : en} />;
}
