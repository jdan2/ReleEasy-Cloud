import { AppOptions } from '../api/models';
import { TEMPLATES, defaultOptions, describeOptions, findTemplate, isVisible, needsRepository, validateOptions } from './template-catalog';

const spring = findTemplate('springboot-api')!;
const angular = findTemplate('angular-static')!;

describe('Catálogo de plantillas', () => {
  it('ofrece Angular, Spring Boot, Angular + Spring Boot y PostgreSQL', () => {
    expect(TEMPLATES.map((t) => t.id)).toEqual(['angular-static', 'springboot-api', 'angular-springboot', 'postgresql']);
  });

  it('solo las plantillas que compilan código necesitan repositorio', () => {
    expect(TEMPLATES.filter((t) => !needsRepository(t)).map((t) => t.id)).toEqual(['postgresql']);
  });

  it('las claves de opción no se repiten dentro de una plantilla', () => {
    for (const template of TEMPLATES) {
      const keys = template.optionGroups.flatMap((g) => g.fields.map((f) => f.key));
      expect(new Set(keys).size, template.id).toBe(keys.length);
    }
  });

  it('las opciones por defecto son válidas salvo el email de las alarmas activadas y la IP autorizada', () => {
    for (const template of TEMPLATES) {
      const options: AppOptions = { ...defaultOptions(template), notification_email: 'ops@acme.es' };
      if (template.id === 'postgresql') {
        expect(validateOptions(template, options)).toEqual(['IP o rango autorizado: es obligatorio.']);
        options['db_allowed_cidr'] = '203.0.113.10/32';
      }
      expect(validateOptions(template, options), template.id).toEqual([]);
    }
  });

  it('PostgreSQL: la IP autorizada debe ser una IPv4 con prefijo de /8 a /32', () => {
    const postgres = findTemplate('postgresql')!;
    const base = { ...defaultOptions(postgres), db_alarms: false };
    for (const bad of ['0.0.0.0/0', '10.0.0.0/7', '203.0.113.10', '300.1.1.1/32']) {
      expect(validateOptions(postgres, { ...base, db_allowed_cidr: bad }).join(), bad).toContain('IPv4');
    }
    expect(validateOptions(postgres, { ...base, db_allowed_cidr: '203.0.113.0/24' })).toEqual([]);
  });

  it('exige email si hay alarmas activadas', () => {
    const errors = validateOptions(angular, { ...defaultOptions(angular), front_alarms: true, notification_email: '' });
    expect(errors.join()).toContain('Email para alarmas');
  });

  it('exige el dominio solo si se activa "Dominio propio"', () => {
    const base = { ...defaultOptions(angular), front_alarms: false };
    expect(validateOptions(angular, { ...base, custom_domain: false, domain_name: '' })).toEqual([]);
    expect(validateOptions(angular, { ...base, custom_domain: true, domain_name: '' }).join()).toContain('obligatorio');
    expect(validateOptions(angular, { ...base, custom_domain: true, domain_name: 'No Valido' }).join()).toContain('dominio válido');
    expect(validateOptions(angular, { ...base, custom_domain: true, domain_name: 'www.acme.es' }).join()).toContain('Certificado de ACM');
    const cert = 'arn:aws:acm:us-east-1:123456789012:certificate/0f1e2d3c-4b5a-6978-8a9b-0c1d2e3f4a5b';
    expect(validateOptions(angular, { ...base, custom_domain: true, domain_name: 'www.acme.es', acm_certificate_arn: cert.replace('us-east-1', 'eu-west-1') }).join()).toContain('us-east-1');
    expect(validateOptions(angular, { ...base, custom_domain: true, domain_name: 'www.acme.es', acm_certificate_arn: cert })).toEqual([]);
  });

  it('valida rangos numéricos, mínimo ≤ máximo y nombres de variables', () => {
    const base = { ...defaultOptions(spring), backend_alarms: false };
    expect(validateOptions(spring, { ...base, min_instances: 0 }).join()).toContain('Instancias mínimas');
    expect(validateOptions(spring, { ...base, min_instances: 3, max_instances: 2 }).join()).toContain('no puede ser menor');
    expect(validateOptions(spring, { ...base, env_vars: { 'mal-nombre': 'x' } }).join()).toContain('mal-nombre');
    expect(validateOptions(spring, { ...base, env_vars: { RELEASY_TOKEN: 'x' } }).join()).toContain('reservado');
  });

  it('valida la base de datos solo si está activada y rechaza valores fuera del catálogo', () => {
    const base = { ...defaultOptions(spring), backend_alarms: false, db_storage_gb: 5, db_instance_class: 'db.r6g.16xlarge' };
    expect(validateOptions(spring, base)).toEqual([]);
    expect(validateOptions(spring, { ...base, database: true })).toEqual([
      'Tamaño de la base de datos: elige una de las opciones disponibles.',
      'Almacenamiento: debe estar entre 20 y 1000.',
    ]);
    expect(validateOptions(spring, { ...defaultOptions(spring), backend_alarms: false, instance_type: 'p5.48xlarge' })).toEqual([
      'Tipo de instancia: elige una de las opciones disponibles.',
    ]);
  });

  it('muestra los campos dependientes solo cuando se cumple su condición', () => {
    expect(isVisible({ key: 'custom_domain', equals: true }, { custom_domain: false })).toBe(false);
    expect(isVisible({ key: 'custom_domain', equals: true }, { custom_domain: true })).toBe(true);
    expect(isVisible(undefined, {})).toBe(true);
  });

  it('mantiene RUM y X-Ray compatibles con su alcance parcial y describe las alarmas reales', () => {
    const frontFields = angular.optionGroups.flatMap((group) => group.fields);
    const backFields = spring.optionGroups.flatMap((group) => group.fields);
    const frontRum = frontFields.find((field) => field.key === 'front_rum')!;
    const alarms = backFields.find((field) => field.key === 'backend_alarms')!;
    const detailed = backFields.find((field) => field.key === 'detailed_monitoring')!;
    const xray = backFields.find((field) => field.key === 'xray_tracing')!;

    expect(frontRum.help).toContain('no recopila eventos hasta instrumentar el frontend');
    expect(alarms.label).toBe('Alarmas de CPU, errores 5xx y latencia');
    expect(detailed.help).toContain('5 minutos a 1 minuto');
    expect(xray.help).toContain('no crea trazas hasta instrumentar');

    expect(validateOptions(angular, { ...defaultOptions(angular), front_alarms: false, front_rum: true })).toEqual([]);
    expect(validateOptions(spring, { ...defaultOptions(spring), backend_alarms: false, xray_tracing: true })).toEqual([]);
  });

  it('resume los componentes activados para el detalle de la app', () => {
    const summary = describeOptions(spring, { ...defaultOptions(spring), xray_tracing: true, env_vars: { A: '1', B: '2' } });
    expect(summary).toContain('Trazas distribuidas (AWS X-Ray, preparatorio)');
    expect(summary).toContain('Tipo de instancia: t3.small · 2 vCPU · 2 GB (recomendado)');
    expect(summary).toContain('2 variable(s) de entorno');
    expect(summary.some((s) => s.startsWith('Punto de entrada: Balanceador'))).toBe(true);
  });
});
