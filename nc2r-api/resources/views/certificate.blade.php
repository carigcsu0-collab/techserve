<!DOCTYPE html>
<html>
<head>
    <meta charset="utf-8">
    <style>
        @page { size: a4 landscape; margin: 0; }
        body {
            margin: 0;
            font-family: 'DejaVu Serif', serif;
            text-align: center;
            color: #112e54;
        }
        .page {
            height: 100%;
            padding: 20px 34px;
            border: 3px solid #4d94c7;
            position: relative;
        }
        .corner {
            position: absolute;
            width: 110px;
            height: 8px;
            background: #167ba8;
        }
        .corner-top { top: 26px; left: 0; }
        .corner-bottom { bottom: 26px; right: 0; }
        .institution {
            width: 100%;
            border-collapse: collapse;
        }
        .institution td { vertical-align: middle; }
        .logo { width: 58px; height: 58px; }
        .institution-name { font-family: 'DejaVu Sans', sans-serif; line-height: 1.35; }
        .republic { font-size: 11px; }
        .university { color: #b66b00; font-size: 14px; font-weight: bold; }
        .campus { color: #b66b00; font-size: 12px; font-weight: bold; }
        .address { font-size: 10px; }
        .certificate-title {
            margin: 20px 0 0;
            color: #102f61;
            font-size: 40px;
            font-weight: normal;
            letter-spacing: 1px;
        }
        .subtitle {
            color: #102f61;
            font-size: 19px;
            margin-top: -2px;
        }
        .awarded {
            margin-top: 14px;
            color: #2175b7;
            font-family: 'DejaVu Sans', sans-serif;
            font-size: 13px;
            font-weight: bold;
            letter-spacing: 1px;
        }
        .name {
            display: inline-block;
            min-width: 62%;
            margin-top: 10px;
            padding: 0 20px 5px;
            border-bottom: 1px solid #333;
            color: #102f61;
            font-family: 'DejaVu Sans', sans-serif;
            font-size: 29px;
            font-weight: bold;
            font-style: italic;
        }
        .description {
            margin-top: 9px;
            color: #173b69;
            font-size: 14px;
            line-height: 1.5;
        }
        .qualification { font-weight: bold; }
        .date {
            margin-top: 7px;
            color: #173b69;
            font-size: 12px;
        }
        .signatures {
            width: 100%;
            margin-top: 28px;
            border-collapse: collapse;
            color: #102f61;
            font-size: 12px;
        }
        .signatures td { width: 44%; vertical-align: bottom; }
        .signatures .seal-cell { width: 12%; }
        .signature-line { border-top: 1px solid #333; padding-top: 4px; }
        .signer-name { font-weight: bold; }
        .signer-title {
            color: #b66b00;
            font-family: 'DejaVu Sans', sans-serif;
            font-size: 9px;
        }
        .seal {
            width: 52px;
            height: 52px;
            margin: 0 auto;
            border: 3px double #4d94c7;
            border-radius: 50%;
        }
        .seal-inner {
            width: 38px;
            height: 38px;
            margin: 4px auto;
            border: 1px dashed #4d94c7;
            border-radius: 50%;
        }
    </style>
</head>
<body>
    <div class="page">
        <div class="corner corner-top"></div>
        <div class="corner corner-bottom"></div>

        <table class="institution">
            <tr>
                <td width="18%">
                    <img class="logo" src="data:image/png;base64,{{ base64_encode(file_get_contents(public_path('csu-logo.png'))) }}" alt="Cagayan State University logo">
                </td>
                <td class="institution-name">
                    <div class="republic">Republic of the Philippines</div>
                    <div class="university">CAGAYAN STATE UNIVERSITY</div>
                    <div class="campus">CARIG CAMPUS</div>
                    <div class="address">Carig Sur, Tuguegarao City, Cagayan</div>
                </td>
                <td width="18%"></td>
            </tr>
        </table>

        <h1 class="certificate-title">CERTIFICATE</h1>
        <div class="subtitle">OF COMPLETION</div>
        <div class="awarded">IS AWARDED TO</div>
        <div class="name">{{ $name }}</div>

        <div class="description">
            for completing the self-paced training in<br>
            <span class="qualification">{{ $qualificationTitle }}</span>
        </div>
        <div class="date">Issued on {{ $date }}</div>

        <table class="signatures">
            <tr>
                <td>
                    <div class="signature-line">
                        <div class="signer-name">PROF. CHARMIE S. CALVO, DIT</div>
                        <div class="signer-title">CICS Dean</div>
                    </div>
                </td>
                <td class="seal-cell">
                    <div class="seal"><div class="seal-inner"></div></div>
                </td>
                <td>
                    <div class="signature-line">
                        <div class="signer-name">ENGR. AUDY R. QUEBRAL, DPA</div>
                        <div class="signer-title">Campus Executive Officer</div>
                    </div>
                </td>
            </tr>
        </table>
    </div>
</body>
</html>
