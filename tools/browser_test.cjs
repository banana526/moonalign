// Runs against the generated local file in an isolated, offline browser.
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const {pathToFileURL}=require('node:url');

async function test(){
  const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_PATH});
  try{
    const page=await browser.newPage({offline:true,acceptDownloads:true});
    page.setDefaultTimeout(5000);
    const errors=[];
    page.on('pageerror',e=>errors.push(e.message));
    page.on('request',r=>{if(/^https?:/.test(r.url()))errors.push(r.url())});
    await page.goto(pathToFileURL('_build/MoonAlign.html').href);
    const txt=id=>page.locator('#'+id).textContent();
    assert.equal(await txt('hits'),'4 / 6');
    await page.selectOption('#filter','fail');
    assert.equal(await page.locator('tbody tr').count(),2);
    assert.match(await txt('note'),/超过容差/);
    await page.locator('tbody tr').last().press('Enter');
    assert.match(await txt('note'),/没有这个组/);
    await page.selectOption('#example',{index:1});
    assert.equal(await txt('hits'),'4 / 5');
    await page.check('#exact');
    assert.equal(await txt('hits'),'5 / 5');
    await page.selectOption('#example',{index:2});
    assert.equal(await page.locator('tbody tr').nth(1).locator('td').nth(2).textContent(),'1');
    await page.selectOption('#mode','next');
    assert.equal(await page.locator('tbody tr').nth(1).locator('td').nth(2).textContent(),'3');
    const load=async (side,body)=>{
      const chooser=page.waitForEvent('filechooser');
      await page.click('[data-for="'+side+'"]');
      await (await chooser).setFiles({name:'test.csv',mimeType:'text/csv',buffer:Buffer.from(body)});
      await page.waitForFunction(([side,body])=>document.getElementById(side).value===body,[side,body]);
    };
    await load('left','time,group\n-9223372036854775808,"A,B"');
    await load('right','time,group,value\n9223372036854775807,"A,B",<b>literal</b>');
    await page.fill('#limit','18446744073709551615');
    assert.equal(await page.locator('#download').isDisabled(),true);
    await page.click('#go');
    assert.equal(await txt('p95'),'18446744073709551615');
    assert.equal(await page.locator('tbody b').count(),0);
    const downloading=page.waitForEvent('download');
    await page.click('#download');
    const dl=await downloading;
    const out=JSON.parse(fs.readFileSync(await dl.path(),'utf8'));
    assert.equal(out.events[0].time,'-9223372036854775808');
    assert.equal(out.events[0].gap,'18446744073709551615');
    assert.equal(out.readings[out.events[0].candidate].value,'<b>literal</b>');
    await page.fill('#right','1,a,10\nx,a,20');
    await page.click('#go');
    assert.match(await txt('err'),/第 2 行/);
    assert.equal(await page.locator('tbody tr').count(),0);
    await page.click('#reset');
    await page.fill('#left',Array.from({length:51},(_,i)=>i+',光谱').join('\n'));
    await page.click('#go');
    await page.click('#next');
    assert.equal(await page.locator('tbody tr').count(),1);
    await page.click('#prev');
    assert.equal(await page.locator('tbody tr').count(),50);
    await page.setViewportSize({width:375,height:800});
    assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
    for(const term of ['MIT License','Apache License','NOTICE ---','International Digital Economy Academy']){
      assert.ok((await page.locator('footer pre').textContent()).includes(term));
    }
    assert.deepEqual(errors,[]);
    console.log('Offline browser: examples, modes, CSV import, BigInt, literal text, JSON export, invalid rows, pagination, mobile layout, licenses passed.');
  }finally{await browser.close()}
}
test().catch(e=>{console.error(e);process.exitCode=1});
