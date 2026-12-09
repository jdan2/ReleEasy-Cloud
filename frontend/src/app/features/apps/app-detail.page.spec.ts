import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { ComponentFixture, TestBed } from '@angular/core/testing';
import { provideRouter } from '@angular/router';
import { Release } from '../../core/api/models';
import { APP_CONFIG } from '../../core/config/app-config';
import { ACTIVE_POLL_MS, IDLE_POLL_MS } from '../../shared/polling-policy';
import { TEST_CONFIG, aRelease, anApp } from '../../../testing/test-data';
import { AuthService } from '../../core/auth/auth.service';
import { AppDetailPage } from './app-detail.page';

describe('AppDetailPage', () => {
  const appUrl = `${TEST_CONFIG.apiUrl}/api/apps/a-1`;
  let fixture: ComponentFixture<AppDetailPage>;
  let backend: HttpTestingController;

  beforeEach(() => {
    vi.useFakeTimers();
    TestBed.configureTestingModule({
      imports: [AppDetailPage],
      providers: [
        { provide: APP_CONFIG, useValue: TEST_CONFIG },
        provideRouter([]),
        provideHttpClient(),
        provideHttpClientTesting(),
      ],
    });
    backend = TestBed.inject(HttpTestingController);
    fixture = TestBed.createComponent(AppDetailPage);
    fixture.componentRef.setInput('appId', 'a-1');
    fixture.detectChanges();
  });

  afterEach(() => {
    fixture.destroy();
    vi.useRealTimers();
  });

  function respond(
    releases: Release[],
    url = 'https://d111.cloudfront.net',
    monitoring: ReturnType<typeof anApp>['monitoring'] = null,
  ): void {
    backend.expectOne(appUrl).flush(anApp({ url, monitoring }));
    backend.expectOne(`${appUrl}/releases`).flush(releases);
    fixture.detectChanges();
  }

  function text(): string {
    return (fixture.nativeElement as HTMLElement).textContent ?? '';
  }

  it('muestra el historial con estado, SHA corto, mensaje y error', () => {
    respond([
      aRelease('FAILED', { id: 'r-2', errorMessage: 'terraform apply falló' }),
      aRelease('SUCCEEDED', { id: 'r-1' }),
    ]);

    expect(text()).toContain('FAILED');
    expect(text()).toContain('SUCCEEDED');
    expect(text()).toContain('9f2c1e0');
    expect(text()).toContain('Merge pull request #7');
    expect(text()).toContain('terraform apply falló');
    expect(text()).toContain('https://d111.cloudfront.net');
  });

  it(`refresca cada ${ACTIVE_POLL_MS} ms mientras hay un release en curso`, () => {
    respond([aRelease('RUNNING')]);
    expect(text()).toContain('Despliegue en curso');

    vi.advanceTimersByTime(ACTIVE_POLL_MS);
    respond([aRelease('SUCCEEDED')]);

    expect(text()).not.toContain('Despliegue en curso');
    vi.advanceTimersByTime(ACTIVE_POLL_MS);
    backend.expectNone(appUrl);
    vi.advanceTimersByTime(IDLE_POLL_MS - ACTIVE_POLL_MS);
    respond([aRelease('SUCCEEDED')]);
  });

  function redeployButton(): HTMLButtonElement {
    const buttons = Array.from((fixture.nativeElement as HTMLElement).querySelectorAll('button'));
    return buttons.find((b) => /Redesplegar|Redesplegando/.test(b.textContent ?? '')) as HTMLButtonElement;
  }

  it('Redesplegar lanza el despliegue, se deshabilita mientras tanto y refresca los releases', () => {
    respond([aRelease('FAILED', { id: 'r-1' })]);
    expect(redeployButton().disabled).toBe(false);

    redeployButton().click();
    fixture.detectChanges();
    const request = backend.expectOne({ method: 'POST', url: `${appUrl}/releases` });
    expect(redeployButton().disabled).toBe(true);
    expect(redeployButton().textContent).toContain('Redesplegando');

    request.flush(aRelease('PENDING', { id: 'r-2' }));
    fixture.detectChanges();
    expect(redeployButton().disabled).toBe(false);
    expect(text()).toContain('Despliegue lanzado');
    respond([aRelease('PENDING', { id: 'r-2' }), aRelease('FAILED', { id: 'r-1' })]);
    expect(text()).toContain('PENDING');
  });

  it('Redesplegar muestra el error de la API y reactiva el botón sin refrescar', () => {
    respond([aRelease('SUCCEEDED')]);

    redeployButton().click();
    backend
      .expectOne({ method: 'POST', url: `${appUrl}/releases` })
      .flush(
        { status: 409, detail: 'El último commit ya tiene un release en curso o desplegado correctamente.' },
        { status: 409, statusText: 'Conflict' },
      );
    fixture.detectChanges();

    expect(text()).toContain('ya tiene un release en curso');
    expect(redeployButton().disabled).toBe(false);
    backend.expectNone(appUrl);
  });

  it('muestra un enlace seguro al dashboard cuando la referencia está completa', () => {
    const consoleUrl = 'https://eu-west-1.console.aws.amazon.com/cloudwatch/home?region=eu-west-1#dashboards:name=releasy-api';
    respond([aRelease('SUCCEEDED')], 'https://d111.cloudfront.net', {
      dashboardName: 'releasy-api',
      region: 'eu-west-1',
      accountId: '123456789012',
      consoleUrl,
    });

    const link = Array.from((fixture.nativeElement as HTMLElement).querySelectorAll('a'))
      .find((anchor) => anchor.textContent?.includes('Abrir monitorización en AWS'));
    expect(link?.getAttribute('href')).toBe(consoleUrl);
    expect(link?.getAttribute('target')).toBe('_blank');
    expect(link?.getAttribute('rel')).toBe('noopener');
    expect(text()).toContain('Inicia sesión en la cuenta AWS 123456789012');
  });

  it('oculta el enlace de monitorización para aplicaciones antiguas', () => {
    respond([aRelease('SUCCEEDED')]);

    expect(text()).not.toContain('Abrir monitorización en AWS');
    expect(text()).toContain('Coste mensual estimado');
  });

  it('indica que la URL es provisional hasta el primer despliegue correcto', () => {
    respond([], 'https://tienda-acme.apps.releasy.local');

    expect(text()).toContain('Provisional');
    expect(text()).toContain('Aún no hay releases');
  });
});

describe('AppDetailPage (administrador)', () => {
  it('no muestra el botón Redesplegar: el administrador es de solo lectura', () => {
    vi.useFakeTimers();
    TestBed.configureTestingModule({
      imports: [AppDetailPage],
      providers: [
        { provide: APP_CONFIG, useValue: TEST_CONFIG },
        provideRouter([]),
        provideHttpClient(),
        provideHttpClientTesting(),
      ],
    });
    const auth = TestBed.inject(AuthService);
    auth.start({
      token: 'admin-token',
      user: { id: 'admin', email: 'admin', name: 'Administrador', role: 'ADMIN', tenantId: null },
    });
    const backend = TestBed.inject(HttpTestingController);
    const fixture = TestBed.createComponent(AppDetailPage);
    fixture.componentRef.setInput('appId', 'a-1');
    fixture.detectChanges();
    backend.expectOne(`${TEST_CONFIG.apiUrl}/api/apps/a-1`).flush(anApp());
    backend.expectOne(`${TEST_CONFIG.apiUrl}/api/apps/a-1/releases`).flush([aRelease('FAILED')]);
    fixture.detectChanges();

    const labels = Array.from((fixture.nativeElement as HTMLElement).querySelectorAll('button')).map((b) => b.textContent);
    expect(labels.some((l) => /Redesplegar/.test(l ?? ''))).toBe(false);
    expect(labels.some((l) => /Actualizar/.test(l ?? ''))).toBe(true);

    fixture.destroy();
    auth.logout();
    vi.useRealTimers();
  });
});
