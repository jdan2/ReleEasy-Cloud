import { AppOptions } from '../api/models';
import { defaultOptions, findTemplate } from '../templates/template-catalog';
import { Template } from '../templates/template.model';
import { AWS_PRICES, HOURS_PER_MONTH, PLATFORM_FEE_PER_APP_USD } from './aws-prices';
import { CostEstimate, estimateMonthlyCost } from './cost-estimator';

const angular = findTemplate('angular-static')!;
const spring = findTemplate('springboot-api')!;
const fullstack = findTemplate('angular-springboot')!;

function estimate(template: Template, options: AppOptions = {}, usage = {}): CostEstimate {
  return estimateMonthlyCost(template, { ...defaultOptions(template), ...options }, usage);
}

function services(e: CostEstimate): string[] {
  return e.lines.map((l) => l.service);
}

describe('estimateMonthlyCost', () => {
  it('Angular: calcula CloudFront según visitas y peso de página', () => {
    const e = estimate(angular, { front_alarms: false }, { pageViewsPerMonth: 100_000, pageWeightMb: 1.024 });

    // 100.000 visitas × 1,024 MB = 100 GB servidos y 1.000.000 de peticiones
    const cloudFront = e.lines.find((l) => l.service === 'CloudFront')!;
    expect(cloudFront.monthlyUsd).toBeCloseTo(100 * AWS_PRICES.cloudFront.perGbOut + 100 * AWS_PRICES.cloudFront.per10kHttpsRequests, 2);
    expect(services(e)).toEqual(['CloudFront', 'S3']);
  });

  it('cada componente opcional añade su línea al desglose', () => {
    const e = estimate(angular, { waf: true, front_rum: true, front_alarms: true, custom_domain: true }, { pageViewsPerMonth: 10_000, pageWeightMb: 1 });

    expect(services(e)).toEqual(
      expect.arrayContaining(['AWS WAF', 'CloudWatch RUM', 'CloudWatch Alarms', 'Route 53 + ACM']),
    );
    expect(e.lines.find((l) => l.service === 'AWS WAF')!.monthlyUsd).toBeGreaterThanOrEqual(AWS_PRICES.waf.perWebAcl);
  });

  it('el total suma la infraestructura AWS y la cuota de la plataforma', () => {
    const e = estimate(spring, {}, { apiRequestsPerMonth: 1_000_000, responseSizeKb: 10 });
    const sum = e.lines.reduce((acc, l) => acc + l.monthlyUsd, 0);

    expect(e.awsMonthlyUsd).toBeCloseTo(sum, 1);
    expect(e.platformFeeUsd).toBe(PLATFORM_FEE_PER_APP_USD);
    expect(e.totalMonthlyUsd).toBeCloseTo(e.awsMonthlyUsd + PLATFORM_FEE_PER_APP_USD, 2);
  });

  it('Spring Boot: EC2 depende del tipo y número de instancias', () => {
    const small = estimate(spring, { instance_type: 't3.small', min_instances: 1, max_instances: 1 }, {});
    const big = estimate(spring, { instance_type: 't3.large', min_instances: 2, max_instances: 2 }, {});
    const ec2 = (e: CostEstimate): number => e.lines.find((l) => l.service === 'EC2 Auto Scaling')!.monthlyUsd;

    const disk = 20 * AWS_PRICES.ebs.gp3PerGbMonth;
    expect(ec2(small)).toBeCloseTo(AWS_PRICES.ec2PerHour['t3.small'] * HOURS_PER_MONTH + disk, 1);
    expect(ec2(big)).toBeCloseTo(2 * (AWS_PRICES.ec2PerHour['t3.large'] * HOURS_PER_MONTH + disk), 1);
    expect(services(small)).not.toContain('ECS Fargate');
  });

  it('con autoescalado informa del coste si escala al máximo', () => {
    const e = estimate(spring, { min_instances: 1, max_instances: 3 }, {});
    expect(e.awsMaxMonthlyUsd).toBeGreaterThan(e.awsMonthlyUsd);

    const fixed = estimate(spring, { min_instances: 2, max_instances: 2 }, {});
    expect(fixed.awsMaxMonthlyUsd).toBe(fixed.awsMonthlyUsd);
  });

  it('API Gateway se suma al balanceador interno y cobra por petición', () => {
    const alb = estimate(spring, { api_exposure: 'alb' }, { apiRequestsPerMonth: 1_000_000 });
    const gateway = estimate(spring, { api_exposure: 'api_gateway' }, { apiRequestsPerMonth: 1_000_000 });

    expect(services(alb)).toEqual(expect.arrayContaining(['Application Load Balancer', 'CloudFront (HTTPS de la API)']));
    expect(services(alb)).not.toContain('API Gateway');
    expect(services(gateway)).toEqual(expect.arrayContaining(['Application Load Balancer', 'API Gateway']));
    expect(services(gateway)).not.toContain('CloudFront (HTTPS de la API)');
    expect(gateway.lines.find((l) => l.service === 'API Gateway')!.monthlyUsd).toBeCloseTo(AWS_PRICES.apiGateway.perMillionHttpApiRequests, 2);
  });

  it('las integraciones parciales cuestan cero y la monitorización detallada depende de las instancias', () => {
    const e = estimate(
      spring,
      { xray_tracing: true, detailed_monitoring: true, min_instances: 2, max_instances: 2 },
      { apiRequestsPerMonth: 2_000_000 },
    );

    expect(e.lines.find((l) => l.service === 'AWS X-Ray')).toMatchObject({
      monthlyUsd: 0,
      detail: expect.stringContaining('sin instrumentación'),
    });
    expect(e.lines.find((l) => l.service === 'Monitorización detallada')!.monthlyUsd).toBeCloseTo(2 * 7 * AWS_PRICES.cloudWatch.perCustomMetric, 2);
  });

  it('Spring Boot con API Gateway cobra la transferencia de datos hacia internet', () => {
    const e = estimate(spring, { api_exposure: 'api_gateway' }, { apiRequestsPerMonth: 1_048_576, responseSizeKb: 10 });
    // 1.048.576 respuestas × 10 KB = 10 GB
    expect(e.lines.find((l) => l.service === 'Transferencia de datos')!.monthlyUsd).toBeCloseTo(10 * AWS_PRICES.dataTransfer.perGbOutToInternet, 2);
  });

  it('Spring Boot con balanceador sirve la API por CloudFront (HTTPS)', () => {
    const e = estimate(spring, { api_exposure: 'alb' }, { apiRequestsPerMonth: 1_048_576, responseSizeKb: 10 });

    expect(services(e)).toContain('CloudFront (HTTPS de la API)');
    expect(services(e)).not.toContain('Transferencia de datos');
  });

  it('Angular + Spring Boot sirve la API a través de CloudFront', () => {
    const e = estimate(fullstack, {}, { pageViewsPerMonth: 10_000, pageWeightMb: 1, apiRequestsPerMonth: 100_000, responseSizeKb: 10 });

    expect(services(e)).toEqual(expect.arrayContaining(['CloudFront', 'S3', 'EC2 Auto Scaling', 'CloudFront (/api/*)']));
    expect(services(e)).not.toContain('Transferencia de datos');
  });

  it('sin base de datos no aparece RDS; con ella se suman instancia, almacenamiento y secreto', () => {
    const sin = estimate(spring);
    const con = estimate(spring, { database: true, db_instance_class: 'db.t4g.micro', db_storage_gb: 20, backend_alarms: false });

    expect(services(sin)).not.toContain('RDS PostgreSQL');
    expect(services(con)).toEqual(expect.arrayContaining(['RDS PostgreSQL', 'Copias de seguridad de RDS', 'Secrets Manager']));
    expect(con.lines.find((l) => l.service === 'RDS PostgreSQL')!.monthlyUsd).toBeCloseTo(
      AWS_PRICES.rds.perHour['db.t4g.micro'] * HOURS_PER_MONTH + 20 * AWS_PRICES.rds.gp3PerGbMonth,
      2,
    );
  });

  it('Multi-AZ duplica el coste de la instancia y del almacenamiento de RDS', () => {
    const rds = (multiAz: boolean) =>
      estimate(fullstack, { database: true, db_multi_az: multiAz }).lines.find((l) => l.service === 'RDS PostgreSQL')!.monthlyUsd;

    expect(rds(true)).toBeCloseTo(2 * rds(false), 2);
  });

  it('PostgreSQL independiente: solo la base de datos, sin NAT ni instancias', () => {
    const postgres = findTemplate('postgresql')!;
    const e = estimate(postgres, { db_allowed_cidr: '203.0.113.10/32', db_alarms: true });

    expect(services(e)).toEqual(
      expect.arrayContaining(['RDS PostgreSQL', 'Secrets Manager', 'CloudWatch Logs (PostgreSQL)', 'CloudWatch Alarms']),
    );
    expect(services(e)).not.toContain('NAT Gateway');
    expect(services(e)).not.toContain('EC2 Auto Scaling');
    expect(e.awsMaxMonthlyUsd).toBe(e.awsMonthlyUsd);
  });

  it('cuenta 2 alarmas front, 3 backend y 3 RDS sin duplicar la base de datos', () => {
    const front = estimate(angular, { front_alarms: true });
    const back = estimate(spring, { backend_alarms: true, database: false });
    const backWithDb = estimate(spring, { backend_alarms: true, database: true });

    expect(front.lines.find((line) => line.detail === '2 alarmas del front')?.monthlyUsd).toBeCloseTo(2 * AWS_PRICES.cloudWatch.perAlarm, 2);
    expect(back.lines.find((line) => line.detail === '3 alarmas del backend')?.monthlyUsd).toBeCloseTo(3 * AWS_PRICES.cloudWatch.perAlarm, 2);
    expect(backWithDb.lines.filter((line) => line.detail === '3 alarmas de la base de datos')).toHaveLength(1);
    expect(
      backWithDb.lines
        .filter((line) => line.service === 'CloudWatch Alarms')
        .reduce((total, line) => total + line.monthlyUsd, 0),
    ).toBeCloseTo(6 * AWS_PRICES.cloudWatch.perAlarm, 2);
  });

  it('no cobra telemetría sin instrumentar ni inventa un coste del dashboard', () => {
    const e = estimate(fullstack, { front_rum: true, xray_tracing: true });

    expect(e.lines.find((line) => line.service === 'CloudWatch RUM')?.monthlyUsd).toBe(0);
    expect(e.lines.find((line) => line.service === 'AWS X-Ray')?.monthlyUsd).toBe(0);
    expect(services(e).some((service) => service.toLowerCase().includes('dashboard'))).toBe(false);
    expect(e.assumptions.some((assumption) => assumption.includes('dashboard de CloudWatch no se incluye'))).toBe(true);
  });
});
