@IsTest
private class VentasInformadasDuplicateUtilTest {

    @IsTest
    static void marcarDuplicadoMismoLoteYDistintoComprobante() {
        Test_TestUtils.disableFlows();

        Ventas_Informadas__c base = new Ventas_Informadas__c(
            CUIT_Originante__c = '30709538418',
            CUIT_Destinatario__c = '30711969523',
            Variedad__c = 'SOJA DM 4615',
            Cantidad_de_Bolsas__c = 1000,
            Campana_de_Ventas__c = '2025',
            Categoria__c = 'Primera Multiplicación',
            N_de_Comprobante__c = '2606767922'
        );
        insert base;

        Ventas_Informadas__c duplicada = new Ventas_Informadas__c(
            CUIT_Originante__c = '30709538418',
            CUIT_Destinatario__c = '30711969523',
            Variedad__c = 'SOJA DM 4615',
            Cantidad_de_Bolsas__c = 1000,
            Campana_de_Ventas__c = '2025',
            Categoria__c = 'Primera Multiplicación',
            N_de_Comprobante__c = '2607768890'
        );

        Test.startTest();
        insert duplicada;
        Test.stopTest();

        duplicada = [
            SELECT Resultado__c, Estado__c
            FROM Ventas_Informadas__c
            WHERE Id = :duplicada.Id
        ];
        System.assertEquals(
            VentasInformadasDuplicateUtil.MSG_DUPLICADO,
            duplicada.Resultado__c,
            'Debe marcar duplicado aunque cambie el N° de comprobante.'
        );
        System.assertEquals('Preprocesado', duplicada.Estado__c);
    }

    @IsTest
    static void noMarcaSiCambiaCantidad() {
        Test_TestUtils.disableFlows();

        insert new Ventas_Informadas__c(
            CUIT_Originante__c = '20111111111',
            CUIT_Destinatario__c = '20222222222',
            Variedad__c = 'VAR-X',
            Cantidad_de_Bolsas__c = 500,
            Campana_de_Ventas__c = '2024',
            Categoria__c = 'Pre Básica',
            N_de_Comprobante__c = 'A-1'
        );

        Ventas_Informadas__c otra = new Ventas_Informadas__c(
            CUIT_Originante__c = '20111111111',
            CUIT_Destinatario__c = '20222222222',
            Variedad__c = 'VAR-X',
            Cantidad_de_Bolsas__c = 501,
            Campana_de_Ventas__c = '2024',
            Categoria__c = 'Pre Básica',
            N_de_Comprobante__c = 'A-2'
        );

        Test.startTest();
        insert otra;
        Test.stopTest();

        otra = [SELECT Resultado__c FROM Ventas_Informadas__c WHERE Id = :otra.Id];
        System.assertNotEquals(VentasInformadasDuplicateUtil.MSG_DUPLICADO, otra.Resultado__c);
    }

    @IsTest
    static void marcaCruzadoNeogenAcaVsGdm() {
        Test_TestUtils.disableFlows();

        Account gdm = Test_TestUtils.crearObtentor(false);
        gdm.Clave_Unica__c = 'gdm-dup-se332';
        gdm.Id_Obtentor__c = '85';
        gdm.N_CUIT__c = '30616275905';
        gdm.Nombre_Obtentor__c = 'GDM';
        insert gdm;

        Cultivo__c soja = Test_TestUtils.crearCultivo('SOJA', 75);
        Variedad__c variedad = new Variedad__c(
            Name = 'NEO 47',
            Cultivar_INASE__c = 'NEO 47',
            Cultivo__c = soja.Id,
            Obtentor_Comercializa__c = gdm.Id
        );
        insert variedad;

        insert new Ventas_Informadas__c(
            CUIT_Originante__c = '30616275905',
            CUIT_Destinatario__c = '33693450239',
            Variedad__c = 'NEO 47',
            Cantidad_de_Bolsas__c = 1000,
            Campana_de_Ventas__c = '2025',
            Categoria__c = 'Original',
            N_de_Comprobante__c = 'GDM-1'
        );

        List<Variedad__c> dbgVariedades = [
            SELECT Cultivar_INASE__c, Cultivo__r.Name, Obtentor_Comercializa__r.N_CUIT__c, Obtentor_Comercializa__r.Id_Obtentor__c
            FROM Variedad__c WHERE Cultivar_INASE__c = 'NEO 47'
        ];
        System.assertEquals(1, dbgVariedades.size(), 'DUP-SE332 variedades NEO 47: ' + dbgVariedades);
        System.assertEquals('85', dbgVariedades[0].Obtentor_Comercializa__r.Id_Obtentor__c, 'DUP-SE332 IdObtentor: ' + dbgVariedades[0].Obtentor_Comercializa__r.Id_Obtentor__c);
        System.assertEquals('30616275905', dbgVariedades[0].Obtentor_Comercializa__r.N_CUIT__c, 'DUP-SE332 CuitGdm: ' + dbgVariedades[0].Obtentor_Comercializa__r.N_CUIT__c);
        List<Ventas_Informadas__c> dbgVentas = [
            SELECT CUIT_Originante__c, CUIT_Destinatario__c, Variedad__c, Cantidad_de_Bolsas__c, Campana_de_Ventas__c, Categoria__c
            FROM Ventas_Informadas__c WHERE CUIT_Destinatario__c = '33693450239'
        ];
        System.assertEquals(1, dbgVentas.size(), 'DUP-SE332 ventas destino: ' + dbgVentas);
        System.assertEquals('30616275905', dbgVentas[0].CUIT_Originante__c, 'DUP-SE332 venta origen: ' + dbgVentas[0].CUIT_Originante__c);
        System.assertEquals('NEO 47', dbgVentas[0].Variedad__c, 'DUP-SE332 venta variedad: ' + dbgVentas[0].Variedad__c);
        System.assertEquals(1000, dbgVentas[0].Cantidad_de_Bolsas__c, 'DUP-SE332 venta cant: ' + dbgVentas[0].Cantidad_de_Bolsas__c);
        System.assertEquals('2025', dbgVentas[0].Campana_de_Ventas__c, 'DUP-SE332 venta campana: ' + dbgVentas[0].Campana_de_Ventas__c);
        System.assertEquals('Original', dbgVentas[0].Categoria__c, 'DUP-SE332 venta categoria: ' + dbgVentas[0].Categoria__c);

        Ventas_Informadas__c deAca = new Ventas_Informadas__c(
            CUIT_Originante__c = '30500120882',
            CUIT_Destinatario__c = '33693450239',
            Variedad__c = 'NEO 47',
            Cantidad_de_Bolsas__c = 1000,
            Campana_de_Ventas__c = '2025',
            Categoria__c = 'Original'
        );

        Test.startTest();
        VentasInformadasDuplicateUtil.marcarDuplicadoCruzadoNeogen(
            new List<Ventas_Informadas__c>{ deAca }
        );
        Test.stopTest();

        System.assertEquals(
            VentasInformadasDuplicateUtil.MSG_DUPLICADO,
            deAca.Resultado__c,
            'SE-332: A.C.A no duplica la venta que ya informó GDM.'
        );
        System.assertEquals('Preprocesado', deAca.Estado__c);
    }

    @IsTest
    static void bordesNulosYVacios() {
        Test_TestUtils.disableFlows();
        System.assertEquals(null, VentasInformadasDuplicateUtil.key(null));
        VentasInformadasDuplicateUtil.marcarDuplicados(null);
        VentasInformadasDuplicateUtil.marcarDuplicados(new List<Ventas_Informadas__c>());
        VentasInformadasDuplicateUtil.marcarDuplicadoCruzadoNeogen(null);
        VentasInformadasDuplicateUtil.marcarDuplicadoCruzadoNeogen(new List<Ventas_Informadas__c>());
        VentasInformadasDuplicateUtil.marcarDuplicadoCruzadoNeogen(
            new List<Ventas_Informadas__c>{ new Ventas_Informadas__c() }
        );
    }
}